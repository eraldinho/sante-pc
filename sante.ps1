# Santé PC 2.0.0
# Lecture seule des traces déjà enregistrées par Windows.
# Pas de paramètre en tête : iex ne le relie pas aux arguments.
# Le script ne s'arrête pas par un code de sortie : le résultat est l'objet récapitulatif.

$script:SanteVersion = '2.0.0'
$script:SanteUrl = 'https://raw.githubusercontent.com/eraldinho/sante-pc/v2.0.0/sante.ps1'
$script:SanteIngestUrl = 'https://sante-pc-eg.web.app/api/ingestReport'
$script:SanteAvertissement = "Un rapport sans trace n'innocente pas le matériel."

function New-SanteRow {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Controle,
        [Parameter(Mandatory = $true)][ValidateSet('OK', 'Attention', 'Erreur', 'NonExécuté')][string]$Etat,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Message
    )
    [pscustomobject]@{
        Controle = $Controle
        Etat     = $Etat
        Message  = $Message
    }
}

function Format-SanteNombre {
    [CmdletBinding()]
    param(
        [double]$Nombre,
        [string]$Modele = '{0:0.0}'
    )
    [string]::Format([Globalization.CultureInfo]::InvariantCulture, $Modele, $Nombre)
}

function Format-SanteDate {
    [CmdletBinding()]
    param($Valeur)
    if ($null -eq $Valeur -or [string]$Valeur -eq '') { return 'date inconnue' }
    try {
        $date = [datetime]$Valeur
        return $date.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    }
    catch {
        return [string]$Valeur
    }
}

function Get-SantePireEtat {
    [CmdletBinding()]
    param([string[]]$Etats)
    $pire = 'OK'
    foreach ($etat in @($Etats)) {
        if ($etat -eq 'Erreur') { return 'Erreur' }
        if ($etat -eq 'Attention') { $pire = 'Attention' }
    }
    $pire
}

function Test-SanteAdministrator {
    [CmdletBinding()]
    param()
    $identite = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal -ArgumentList $identite
    [bool]$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-SantePorteAdmin {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Controle)
    $admin = $false
    try { $admin = [bool](Test-SanteAdministrator) }
    catch { $admin = $false }
    if ($admin) { return $null }
    New-SanteRow -Controle $Controle -Etat 'NonExécuté' -Message 'Droits administrateur requis.'
}

function Add-SanteLignes {
    [CmdletBinding()]
    param($Liste, $Valeur)
    foreach ($ligne in @($Valeur)) {
        if ($null -eq $ligne) { continue }
        if ($null -eq $ligne.PSObject.Properties['Controle']) { continue }
        [void]$Liste.Add($ligne)
    }
}

function Get-SanteSummary {
    [CmdletBinding()]
    param($Lignes)
    $pire = 'OK'
    $note = $false
    $erreur = $false
    foreach ($ligne in @($Lignes)) {
        if ($null -eq $ligne) { continue }
        if ([string]$ligne.Controle -eq 'Récapitulatif') { continue }
        if ([string]$ligne.Etat -eq 'NonExécuté') { continue }
        if ([string]$ligne.Etat -eq 'OK') {
            $note = $true
            continue
        }
        if ([string]$ligne.Etat -eq 'Attention') {
            $note = $true
            if ($pire -ne 'Erreur') { $pire = 'Attention' }
            continue
        }
        if ([string]$ligne.Etat -eq 'Erreur') {
            $note = $true
            $erreur = $true
            $pire = 'Erreur'
        }
    }
    if (-not $note) {
        $etat = 'NonExécuté'
        $message = 'Aucun contrôle noté.'
    }
    else {
        $etat = $pire
        $message = 'Pire état : ' + $etat + '.'
    }
    if (-not $erreur) {
        $message = $message + ' ' + $script:SanteAvertissement
    }
    New-SanteRow -Controle 'Récapitulatif' -Etat $etat -Message $message
}

function Test-SanteAucunEvenement {
    [CmdletBinding()]
    param($Erreur)
    $texte = [string]$Erreur.Exception.Message + ' ' + [string]$Erreur.FullyQualifiedErrorId
    $texte -match 'No events were found|Aucun événement|NoMatchingEventsFound'
}

function Get-SanteWinEvent {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Journal,
        [string[]]$Fournisseur,
        [int[]]$Identifiant,
        [int[]]$Niveau,
        [Parameter(Mandatory = $true)][int]$Heures,
        [int]$Max = 40
    )
    $seuil = (Get-Date).AddHours(0 - $Heures)
    $filtre = @{
        LogName   = $Journal
        StartTime = $seuil
    }
    $noms = @()
    if ($Fournisseur) { $noms = @($Fournisseur | Where-Object { $_ }) }
    if ($noms.Count -gt 1) {
        $vus = New-Object 'System.Collections.Generic.HashSet[string]'
        $collecte = New-Object System.Collections.Generic.List[object]
        $refus = $null
        foreach ($nom in $noms) {
            try {
                foreach ($evenement in @(Get-SanteWinEvent -Journal $Journal -Fournisseur @($nom) -Identifiant $Identifiant -Niveau $Niveau -Heures $Heures -Max $Max)) {
                    if ($null -eq $evenement) { continue }
                    $cle = [string]$evenement.RecordId
                    if ($cle -and -not $vus.Add($cle)) { continue }
                    [void]$collecte.Add($evenement)
                    if ($collecte.Count -ge $Max) { break }
                }
            }
            catch {
                if (Test-SanteAucunEvenement $_) { }
                else { $refus = $_ }
            }
            if ($collecte.Count -ge $Max) { break }
        }
        if ($collecte.Count -eq 0 -and $null -ne $refus) { throw $refus }
        return $collecte.ToArray()
    }
    if ($noms.Count -eq 1) { $filtre['ProviderName'] = $noms[0] }
    if ($Identifiant -and @($Identifiant).Count -gt 0) { $filtre['Id'] = @($Identifiant) }
    if ($Niveau -and @($Niveau).Count -gt 0) { $filtre['Level'] = @($Niveau) }
    try {
        $brut = Get-WinEvent -FilterHashtable $filtre -MaxEvents $Max -ErrorAction Stop
    }
    catch {
        if (Test-SanteAucunEvenement $_) { return }
        throw
    }
    foreach ($evenement in @($brut)) {
        if ($null -eq $evenement) { continue }
        if ($null -ne $evenement.TimeCreated) {
            try {
                if ([datetime]$evenement.TimeCreated -lt $seuil) { continue }
            }
            catch { $null = $_.Exception.Message }
        }
        $evenement
    }
}

function ConvertTo-SanteHex {
    [CmdletBinding()]
    param($Valeur)
    if ($null -eq $Valeur) { return '' }
    $texte = [string]$Valeur
    if ($texte -match '0x[0-9A-Fa-f]{8}') { return $Matches[0].ToLower() }
    $nombre = $null
    if ($Valeur -is [int] -or $Valeur -is [long] -or $Valeur -is [uint32] -or $Valeur -is [decimal]) {
        $nombre = [int64]$Valeur
    }
    else {
        $parse = 0L
        $styles = [Globalization.NumberStyles]::Integer
        $ok = [long]::TryParse($texte, $styles, [Globalization.CultureInfo]::InvariantCulture, [ref]$parse)
        if (-not $ok) { return '' }
        $nombre = $parse
    }
    if ($nombre -eq 0) { return '' }
    $modulo = $nombre -band [int64]4294967295
    '0x{0:x8}' -f $modulo
}

function Get-SanteLibelleHresult {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Hex)
    $table = @{
        '0x80073712' = 'Magasin de composants incohérent'
        '0x800f0831' = 'Magasin CBS corrompu'
        '0x800f081f' = 'Fichiers sources introuvables'
        '0x80073701' = 'Composant manquant'
        '0x800736cc' = 'Empreinte de fichier différente du manifeste'
        '0x800f0830' = "Image plus réparable par l'entretien"
    }
    $cle = $Hex.ToLower()
    if ($table.ContainsKey($cle)) { return [string]$table[$cle] }
    $valeur = [Convert]::ToInt64($cle.Substring(2), 16)
    $bas = [Convert]::ToInt64('800f0982', 16)
    $haut = [Convert]::ToInt64('800f0988', 16)
    if ($valeur -ge $bas -and $valeur -le $haut) {
        return "Échec d'un delta de mise à jour cumulative"
    }
    ''
}

function Format-SanteHresult {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Texte)
    if ([string]::IsNullOrWhiteSpace($Texte)) { return '' }
    $vus = @{}
    $parts = New-Object System.Collections.Generic.List[string]
    $trouves = [regex]::Matches($Texte, '0x[0-9A-Fa-f]{8}')
    foreach ($trouve in @($trouves)) {
        $hex = [string]$trouve.Value
        $hex = $hex.ToLower()
        if ($vus.ContainsKey($hex)) { continue }
        $vus[$hex] = $true
        $libelle = Get-SanteLibelleHresult -Hex $hex
        if ($libelle) { [void]$parts.Add($hex + ' ' + $libelle) }
        else { [void]$parts.Add($hex) }
    }
    if ($parts.Count -eq 0) { return '' }
    $parts -join ' ; '
}

function Get-SanteIdentite {
    [CmdletBinding()]
    param()
    $script:SanteIdentity = [pscustomobject]@{ model = ''; bios = ''; windows = ''; uptime = '' }
    try {
        $modele = ''
        $bios = ''
        $windows = ''
        $uptime = ''
        try {
            $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
            foreach ($item in @($cs)) {
                if ($null -eq $item) { continue }
                if ($item.Model) { $modele = [string]$item.Model }
            }
        }
        catch { $null = $_.Exception.Message }
        try {
            $b = Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop
            foreach ($item in @($b)) {
                if ($null -eq $item) { continue }
                if ($item.SMBIOSBIOSVersion) { $bios = [string]$item.SMBIOSBIOSVersion }
            }
        }
        catch { $null = $_.Exception.Message }
        try {
            $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
            foreach ($item in @($os)) {
                if ($null -eq $item) { continue }
                if ($item.Caption) { $windows = [string]$item.Caption }
                if ($item.LastBootUpTime) {
                    $span = (Get-Date) - [datetime]$item.LastBootUpTime
                    $uptime = (Format-SanteNombre -Nombre ([math]::Floor($span.TotalDays)) -Modele '{0:0}') + ' j ' + [string]$span.Hours + ' h'
                }
            }
        }
        catch { $null = $_.Exception.Message }
        if ((-not $modele) -or (-not $bios) -or (-not $windows) -or (-not $uptime)) {
            try {
                $info = Get-ComputerInfo -ErrorAction Stop
                if ($info) {
                    if (-not $modele -and $info.CsModel) { $modele = [string]$info.CsModel }
                    if (-not $bios -and $info.BiosSMBIOSBIOSVersion) { $bios = [string]$info.BiosSMBIOSBIOSVersion }
                    if (-not $windows -and $info.OsName) { $windows = [string]$info.OsName }
                    if (-not $uptime -and $info.OsUptime) {
                        $span = [timespan]$info.OsUptime
                        $uptime = (Format-SanteNombre -Nombre ([math]::Floor($span.TotalDays)) -Modele '{0:0}') + ' j ' + [string]$span.Hours + ' h'
                    }
                }
            }
            catch { $null = $_.Exception.Message }
        }
        $script:SanteIdentity = [pscustomobject]@{
            model   = [string]$modele
            bios    = [string]$bios
            windows = [string]$windows
            uptime  = [string]$uptime
        }
        if (-not $modele -and -not $bios -and -not $windows) {
            return New-SanteRow -Controle 'Identité' -Etat 'NonExécuté' -Message 'Identité illisible.'
        }
        $message = 'Modèle : ' + $modele + '. BIOS : ' + $bios + '. Windows : ' + $windows + '. Uptime : ' + $uptime + '.'
        New-SanteRow -Controle 'Identité' -Etat 'OK' -Message $message
    }
    catch {
        New-SanteRow -Controle 'Identité' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteLettreSysteme {
    [CmdletBinding()]
    param()
    $lecteur = 'C'
    if ($env:SystemDrive -and $env:SystemDrive.Length -ge 1) {
        $lecteur = $env:SystemDrive.Substring(0, 1)
    }
    $lecteur.ToUpper()
}

function Get-SanteVolumes {
    [CmdletBinding()]
    param()
    $lettreSys = Get-SanteLettreSysteme
    $liste = New-Object System.Collections.Generic.List[object]
    $depuisVolume = $false
    try {
        $volumes = Get-Volume -ErrorAction Stop
        foreach ($volume in @($volumes)) {
            if ($null -eq $volume) { continue }
            if (-not $volume.DriveLetter) { continue }
            if ($null -eq $volume.Size -or [double]$volume.Size -le 0) { continue }
            $lettre = ([string]$volume.DriveLetter).Substring(0, 1).ToUpper()
            $libre = [double]$volume.SizeRemaining
            [void]$liste.Add([pscustomobject]@{
                    Lettre  = $lettre
                    Libre   = $libre
                    Taille  = [double]$volume.Size
                    Systeme = ($lettre -eq $lettreSys)
                })
            $depuisVolume = $true
        }
    }
    catch { $null = $_.Exception.Message }
    if ($depuisVolume) { return $liste.ToArray() }
    $disques = Get-CimInstance -ClassName Win32_LogicalDisk -ErrorAction Stop
    foreach ($disque in @($disques)) {
        if ($null -eq $disque) { continue }
        if ([int]$disque.DriveType -ne 3) { continue }
        if (-not $disque.DeviceID) { continue }
        if ($null -eq $disque.Size -or [double]$disque.Size -le 0) { continue }
        $lettre = ([string]$disque.DeviceID).Substring(0, 1).ToUpper()
        [void]$liste.Add([pscustomobject]@{
                Lettre  = $lettre
                Libre   = [double]$disque.FreeSpace
                Taille  = [double]$disque.Size
                Systeme = ($lettre -eq $lettreSys)
            })
    }
    $liste.ToArray()
}

function Get-SanteDisque {
    [CmdletBinding()]
    param()
    try {
        $volumes = @(Get-SanteVolumes | Where-Object { $null -ne $_ })
        if ($volumes.Count -eq 0) {
            return New-SanteRow -Controle 'Disque' -Etat 'NonExécuté' -Message 'Aucun volume lisible.'
        }
        $etats = New-Object System.Collections.Generic.List[string]
        $textes = New-Object System.Collections.Generic.List[string]
        foreach ($volume in $volumes) {
            $pourcent = 100.0 * $volume.Libre / $volume.Taille
            $etat = 'OK'
            if ($pourcent -lt 5) { $etat = 'Erreur' }
            elseif ($pourcent -lt 10 -or ($volume.Systeme -and $volume.Libre -lt 20GB)) { $etat = 'Attention' }
            [void]$etats.Add($etat)
            $go = Format-SanteNombre -Nombre ($volume.Libre / 1GB)
            $pct = Format-SanteNombre -Nombre $pourcent
            $morceau = $volume.Lettre + ': ' + $go + ' Go libres (' + $pct + ' %)'
            if ($volume.Systeme) { $morceau = $morceau + ', système' }
            [void]$textes.Add($morceau)
        }
        $pire = Get-SantePireEtat -Etats $etats.ToArray()
        New-SanteRow -Controle 'Disque' -Etat $pire -Message ($textes -join ' ; ')
    }
    catch {
        New-SanteRow -Controle 'Disque' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteObjetsCim {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Classe,
        [string]$Espace
    )
    if ($Espace) {
        @(Get-CimInstance -Namespace $Espace -ClassName $Classe -ErrorAction Stop | Where-Object { $null -ne $_ })
    }
    else {
        @(Get-CimInstance -ClassName $Classe -ErrorAction Stop | Where-Object { $null -ne $_ })
    }
}

function Get-SanteBatterie {
    [CmdletBinding()]
    param()
    try {
        $batteries = @(Get-SanteObjetsCim -Classe 'Win32_Battery')
        if ($batteries.Count -eq 0) {
            return New-SanteRow -Controle 'Batterie' -Etat 'NonExécuté' -Message 'aucune batterie'
        }
        $prevues = @()
        $pleines = @()
        try { $prevues = @(Get-SanteObjetsCim -Classe 'BatteryStaticData' -Espace 'root\wmi') }
        catch { $null = $_.Exception.Message }
        try { $pleines = @(Get-SanteObjetsCim -Classe 'BatteryFullChargedCapacity' -Espace 'root\wmi') }
        catch { $null = $_.Exception.Message }
        $etats = New-Object System.Collections.Generic.List[string]
        $textes = New-Object System.Collections.Generic.List[string]
        for ($i = 0; $i -lt $batteries.Count; $i++) {
            $bat = $batteries[$i]
            $prevue = $null
            $plein = $null
            if ($i -lt $prevues.Count -and $null -ne $prevues[$i].DesignedCapacity) { $prevue = [double]$prevues[$i].DesignedCapacity }
            if ($null -eq $prevue -and $null -ne $bat.DesignCapacity) { $prevue = [double]$bat.DesignCapacity }
            if ($i -lt $pleines.Count -and $null -ne $pleines[$i].FullChargedCapacity) { $plein = [double]$pleines[$i].FullChargedCapacity }
            if ($null -eq $plein -and $null -ne $bat.FullChargeCapacity) { $plein = [double]$bat.FullChargeCapacity }
            $chargeConnue = $null -ne $bat.EstimatedChargeRemaining
            $pleinNul = ($null -eq $plein -or $plein -le 0)
            $prevueConnue = ($null -ne $prevue -and $prevue -gt 0)
            if (($pleinNul -and $prevueConnue) -or ((-not $chargeConnue) -and $pleinNul)) {
                [void]$etats.Add('Erreur')
                [void]$textes.Add('Charge impossible. Capacité pleine ' + [string]$plein + '. Capacité prévue ' + [string]$prevue + '.')
                continue
            }
            $etat = 'OK'
            $usureTxt = 'usure non exposée'
            if ($null -ne $prevue -and $prevue -gt 0 -and $null -ne $plein -and $plein -gt 0) {
                $usure = 1 - ($plein / $prevue)
                if ($usure -lt 0) { $usure = 0 }
                $usurePct = $usure * 100
                $usureTxt = 'Usure ' + (Format-SanteNombre -Nombre $usurePct) + ' %'
                if ($usure -gt 0.40) { $etat = 'Erreur' }
                elseif ($usure -gt 0.20) { $etat = 'Attention' }
            }
            $chargeTxt = 'charge non lue'
            if ($chargeConnue) {
                $chargeTxt = 'Charge ' + (Format-SanteNombre -Nombre ([double]$bat.EstimatedChargeRemaining)) + ' %'
            }
            [void]$etats.Add($etat)
            [void]$textes.Add($chargeTxt + '. ' + $usureTxt + '. Capacité pleine ' + [string]$plein + '. Capacité prévue ' + [string]$prevue + '.')
        }
        New-SanteRow -Controle 'Batterie' -Etat (Get-SantePireEtat -Etats $etats.ToArray()) -Message ($textes -join ' | ')
    }
    catch {
        New-SanteRow -Controle 'Batterie' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function ConvertTo-SanteCodePnp {
    [CmdletBinding()]
    param($Valeur)
    if ($null -eq $Valeur) { return 0 }
    $texte = [string]$Valeur
    if ($texte -match '^\d+$') { return [int]$texte }
    if ($texte -match '\((\d+)\)') { return [int]$Matches[1] }
    $connus = @{
        'CM_PROB_NONE'               = 0
        'CM_PROB_FAILED_START'       = 10
        'CM_PROB_DISABLED'           = 22
        'CM_PROB_FAILED_INSTALL'     = 28
        'CM_PROB_FAILED_ADD'         = 31
        'CM_PROB_DRIVER_FAILED_LOAD' = 39
        'CM_PROB_FAILED_POST_START'  = 43
    }
    if ($connus.ContainsKey($texte)) { return [int]$connus[$texte] }
    0
}

function Get-SanteInventairePnp {
    [CmdletBinding()]
    param()
    $bruts = New-Object System.Collections.Generic.List[object]
    $erreur = $null
    try {
        foreach ($appareil in @(Get-PnpDevice -ErrorAction Stop)) {
            if ($null -ne $appareil) { [void]$bruts.Add($appareil) }
        }
    }
    catch { $erreur = $_ }
    if ($bruts.Count -eq 0) {
        try {
            foreach ($appareil in @(Get-CimInstance -ClassName Win32_PnPEntity -ErrorAction Stop)) {
                if ($null -ne $appareil) { [void]$bruts.Add($appareil) }
            }
        }
        catch {
            if ($null -ne $erreur) { throw $erreur }
            throw
        }
    }
    $liste = New-Object System.Collections.Generic.List[object]
    foreach ($appareil in $bruts) {
        $nom = [string]$appareil.FriendlyName
        if (-not $nom) { $nom = [string]$appareil.Name }
        $id = [string]$appareil.InstanceId
        if (-not $id) { $id = [string]$appareil.DeviceID }
        $codeSource = $appareil.Problem
        if ($null -eq $codeSource) { $codeSource = $appareil.ConfigManagerErrorCode }
        $service = [string]$appareil.Service
        [void]$liste.Add([pscustomobject]@{
                Nom     = $nom
                Id      = $id
                Code    = (ConvertTo-SanteCodePnp -Valeur $codeSource)
                Service = $service
                Statut  = [string]$appareil.Status
            })
    }
    $liste.ToArray()
}

function Test-SanteAppareilEnDefaut {
    [CmdletBinding()]
    param($Appareil)
    if ($Appareil.Code -ne 0) { return $true }
    $statut = [string]$Appareil.Statut
    if ($statut -eq 'Error' -or $statut -eq 'Degraded') { return $true }
    $false
}

function Get-SanteEtatAppareil {
    [CmdletBinding()]
    param($Appareil)
    $graves = @(10, 28, 31, 39, 43)
    if ($graves -contains [int]$Appareil.Code) { return 'Erreur' }
    'Attention'
}

function Get-SantePeripheriques {
    [CmdletBinding()]
    param()
    try {
        $appareils = @(Get-SanteInventairePnp | Where-Object { $null -ne $_ })
        if ($appareils.Count -eq 0) {
            return New-SanteRow -Controle 'Périphériques' -Etat 'NonExécuté' -Message 'Aucun périphérique lu.'
        }
        $etats = New-Object System.Collections.Generic.List[string]
        $textes = New-Object System.Collections.Generic.List[string]
        foreach ($appareil in $appareils) {
            if (-not (Test-SanteAppareilEnDefaut -Appareil $appareil)) { continue }
            $etat = Get-SanteEtatAppareil -Appareil $appareil
            [void]$etats.Add($etat)
            if ($textes.Count -lt 12) {
                [void]$textes.Add($appareil.Nom + ' code ' + [string]$appareil.Code)
            }
        }
        if ($etats.Count -eq 0) {
            return New-SanteRow -Controle 'Périphériques' -Etat 'OK' -Message 'Aucun périphérique en défaut.'
        }
        New-SanteRow -Controle 'Périphériques' -Etat (Get-SantePireEtat -Etats $etats.ToArray()) -Message ($textes -join ' ; ')
    }
    catch {
        New-SanteRow -Controle 'Périphériques' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SantePilotes {
    [CmdletBinding()]
    param()
    try {
        $appareils = @(Get-SanteInventairePnp | Where-Object { $null -ne $_ })
        if ($appareils.Count -eq 0) {
            return New-SanteRow -Controle 'Pilotes' -Etat 'NonExécuté' -Message 'Aucun périphérique lu.'
        }
        $defauts = @($appareils | Where-Object { Test-SanteAppareilEnDefaut -Appareil $_ })
        if ($defauts.Count -eq 0) {
            return New-SanteRow -Controle 'Pilotes' -Etat 'OK' -Message "Aucun appareil en défaut. Une date de pilote seule ne change pas l'état."
        }
        $signes = @()
        $services = @()
        $entites = @()
        try { $signes = @(Get-CimInstance -ClassName Win32_PnPSignedDriver -ErrorAction Stop | Where-Object { $null -ne $_ }) }
        catch { $null = $_.Exception.Message }
        try { $services = @(Get-CimInstance -ClassName Win32_SystemDriver -ErrorAction Stop | Where-Object { $null -ne $_ }) }
        catch { $null = $_.Exception.Message }
        try { $entites = @(Get-CimInstance -ClassName Win32_PnPEntity -ErrorAction Stop | Where-Object { $null -ne $_ }) }
        catch { $null = $_.Exception.Message }
        $etats = New-Object System.Collections.Generic.List[string]
        $textes = New-Object System.Collections.Generic.List[string]
        foreach ($appareil in $defauts) {
            [void]$etats.Add((Get-SanteEtatAppareil -Appareil $appareil))
            $signe = $null
            foreach ($candidat in $signes) {
                if ([string]$candidat.DeviceID -eq [string]$appareil.Id) { $signe = $candidat; break }
            }
            $service = [string]$appareil.Service
            if (-not $service) {
                foreach ($entite in $entites) {
                    if ([string]$entite.DeviceID -eq [string]$appareil.Id) { $service = [string]$entite.Service; break }
                }
            }
            $sys = ''
            if ($service) {
                foreach ($drv in $services) {
                    if ([string]$drv.Name -eq $service -and [string]$drv.PathName -match '\.sys') {
                        $sys = [string]$drv.PathName
                        break
                    }
                }
            }
            $version = 'version inconnue'
            $date = 'date inconnue'
            $editeur = 'éditeur inconnu'
            if ($signe) {
                if ($signe.DriverVersion) { $version = [string]$signe.DriverVersion }
                $date = Format-SanteDate -Valeur $signe.DriverDate
                if ($signe.DriverProviderName) { $editeur = [string]$signe.DriverProviderName }
            }
            if (-not $sys) { $sys = 'fichier .sys non indiqué' }
            if ($textes.Count -lt 12) {
                [void]$textes.Add($appareil.Nom + ' (code ' + [string]$appareil.Code + ') : version ' + $version + ', date ' + $date + ', éditeur ' + $editeur + ', ' + $sys)
            }
        }
        New-SanteRow -Controle 'Pilotes' -Etat (Get-SantePireEtat -Etats $etats.ToArray()) -Message ($textes -join ' | ')
    }
    catch {
        New-SanteRow -Controle 'Pilotes' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteServices {
    [CmdletBinding()]
    param()
    try {
        $retard = @{}
        try {
            foreach ($service in @(Get-CimInstance -ClassName Win32_Service -ErrorAction Stop)) {
                if ($null -eq $service) { continue }
                if ($service.DelayedAutoStart) { $retard[[string]$service.Name] = $true }
            }
        }
        catch { $null = $_.Exception.Message }
        $lus = @(Get-Service -ErrorAction Stop | Where-Object { $null -ne $_ })
        if ($lus.Count -eq 0) {
            return New-SanteRow -Controle 'Services' -Etat 'NonExécuté' -Message 'Liste de services vide.'
        }
        $arretes = New-Object System.Collections.Generic.List[string]
        foreach ($service in $lus) {
            if ([string]$service.StartType -ne 'Automatic') { continue }
            if ($retard.ContainsKey([string]$service.Name)) { continue }
            if ([string]$service.Status -eq 'Running') { continue }
            if ($arretes.Count -lt 15) { [void]$arretes.Add([string]$service.Name) }
        }
        if ($arretes.Count -eq 0) {
            return New-SanteRow -Controle 'Services' -Etat 'OK' -Message 'Aucun service en démarrage Automatique arrêté. Les services Manual et les démarrages différés sont ignorés.'
        }
        New-SanteRow -Controle 'Services' -Etat 'Attention' -Message ('Services Automatique arrêtés : ' + ($arretes -join ', ') + '.')
    }
    catch {
        New-SanteRow -Controle 'Services' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteJournal {
    [CmdletBinding()]
    param()
    try {
        $critique = 0
        $erreur = 0
        $extraits = New-Object System.Collections.Generic.List[string]
        foreach ($journal in @('System', 'Application')) {
            foreach ($niveau in @(1, 2)) {
                $evenements = @(Get-SanteWinEvent -Journal $journal -Niveau @($niveau) -Heures 48 -Max 30)
                foreach ($evenement in $evenements) {
                    if ($null -eq $evenement) { continue }
                    if ($niveau -eq 1) { $critique++ } else { $erreur++ }
                    if ($extraits.Count -lt 6) {
                        [void]$extraits.Add($journal + ' ' + [string]$evenement.ProviderName + ' ' + [string]$evenement.Id)
                    }
                }
            }
        }
        if ($critique -gt 0) { $etat = 'Erreur' }
        elseif ($erreur -gt 0) { $etat = 'Attention' }
        else { $etat = 'OK' }
        if ($etat -eq 'OK') {
            $message = 'Journal System et Application, 48 h : aucune entrée Critique ni Erreur.'
        }
        else {
            $message = 'Critique : ' + [string]$critique + '. Erreur : ' + [string]$erreur + '. ' + ($extraits -join ' ; ')
        }
        New-SanteRow -Controle 'Journal' -Etat $etat -Message $message
    }
    catch {
        New-SanteRow -Controle 'Journal' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteDefender {
    [CmdletBinding()]
    param()
    try {
        $etat = Get-MpComputerStatus -ErrorAction Stop
        if ($null -eq $etat) {
            return New-SanteRow -Controle 'Defender' -Etat 'NonExécuté' -Message 'État Defender vide.'
        }
        if ($null -eq $etat.RealTimeProtectionEnabled -or $null -eq $etat.AntivirusSignatureLastUpdated) {
            return New-SanteRow -Controle 'Defender' -Etat 'NonExécuté' -Message 'Protection temps réel ou date de signature illisible.'
        }
        $age = (Get-Date) - [datetime]$etat.AntivirusSignatureLastUpdated
        $attention = $false
        if (-not [bool]$etat.RealTimeProtectionEnabled) { $attention = $true }
        if ($age.TotalDays -gt 7) { $attention = $true }
        $scan = 'scan non daté'
        if ($etat.QuickScanEndTime) {
            $ageScan = (Get-Date) - [datetime]$etat.QuickScanEndTime
            $scan = 'dernier scan ' + (Format-SanteNombre -Nombre $ageScan.TotalDays) + ' j'
        }
        $signature = Format-SanteDate -Valeur $etat.AntivirusSignatureLastUpdated
        $message = 'Moteur ' + [string]$etat.AMEngineVersion + '. Signatures ' + [string]$etat.AntivirusSignatureVersion + ' du ' + $signature + '. Temps réel ' + [string]$etat.RealTimeProtectionEnabled + '. ' + $scan + '.'
        if ($attention) {
            return New-SanteRow -Controle 'Defender' -Etat 'Attention' -Message $message
        }
        New-SanteRow -Controle 'Defender' -Etat 'OK' -Message $message
    }
    catch {
        New-SanteRow -Controle 'Defender' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteSecureBoot {
    [CmdletBinding()]
    param()
    try {
        $actif = Confirm-SecureBootUEFI -ErrorAction Stop
        if ($null -eq $actif) {
            return New-SanteRow -Controle 'SecureBoot' -Etat 'NonExécuté' -Message 'Secure Boot illisible.'
        }
        if ([bool]$actif) {
            return New-SanteRow -Controle 'SecureBoot' -Etat 'OK' -Message 'Secure Boot activé.'
        }
        New-SanteRow -Controle 'SecureBoot' -Etat 'Attention' -Message 'Secure Boot désactivé.'
    }
    catch {
        New-SanteRow -Controle 'SecureBoot' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteImage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Controle,
        [Parameter(Mandatory = $true)][ValidateSet('Check', 'Scan')][string]$Mode
    )
    $porte = Get-SantePorteAdmin -Controle $Controle
    if ($null -ne $porte) { return $porte }
    try {
        if ($Mode -eq 'Check') {
            $resultat = Repair-WindowsImage -Online -CheckHealth -ErrorAction Stop
        }
        else {
            $resultat = Repair-WindowsImage -Online -ScanHealth -ErrorAction Stop
        }
        $etatImage = ''
        if ($resultat) {
            $etatImage = [string]$resultat.ImageHealthState
            if (-not $etatImage) { $etatImage = [string]$resultat.HealthState }
        }
        $script:SanteCacheImageEtat = [string]$etatImage
        $script:SanteCacheImagePret = $true
        if ($etatImage -eq 'Healthy') {
            if ($Mode -eq 'Check') {
                $message = "Healthy. Le magasin n'a pas été parcouru."
            }
            else {
                $message = 'Healthy. Le magasin a été parcouru.'
            }
            return New-SanteRow -Controle $Controle -Etat 'OK' -Message $message
        }
        if ($etatImage -eq 'Repairable' -or $etatImage -eq 'NonRepairable') {
            return New-SanteRow -Controle $Controle -Etat 'Erreur' -Message $etatImage
        }
        New-SanteRow -Controle $Controle -Etat 'NonExécuté' -Message ('État image inconnu : ' + $etatImage)
    }
    catch {
        $script:SanteCacheImageEtat = ''
        $script:SanteCacheImagePret = $true
        New-SanteRow -Controle $Controle -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteCheckHealth {
    [CmdletBinding()]
    param()
    Get-SanteImage -Controle 'CheckHealth' -Mode 'Check'
}

function Get-SanteScanHealth {
    [CmdletBinding()]
    param()
    Get-SanteImage -Controle 'ScanHealth' -Mode 'Scan'
}

function Test-SanteCleRedemarrage {
    [CmdletBinding()]
    param()
    $cles = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\SessionsPending'
    )
    foreach ($cle in $cles) {
        if (Test-Path -LiteralPath $cle -ErrorAction Stop) { return $true }
    }
    $false
}

function Get-SanteRedemarrage {
    [CmdletBinding()]
    param()
    try {
        if (Test-SanteCleRedemarrage) {
            return New-SanteRow -Controle 'Redémarrage' -Etat 'Attention' -Message 'redémarrage en attente'
        }
        New-SanteRow -Controle 'Redémarrage' -Etat 'OK' -Message 'Aucune clé RebootPending ni SessionsPending.'
    }
    catch {
        New-SanteRow -Controle 'Redémarrage' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteTexteEvenement {
    [CmdletBinding()]
    param($Evenement)
    $morceaux = New-Object System.Collections.Generic.List[string]
    if ($Evenement.Message) { [void]$morceaux.Add([string]$Evenement.Message) }
    foreach ($prop in @($Evenement.Properties)) {
        if ($null -eq $prop) { continue }
        $valeur = $prop.Value
        if ($null -eq $valeur) { $valeur = $prop }
        $hex = ConvertTo-SanteHex -Valeur $valeur
        if ($hex) { [void]$morceaux.Add($hex) }
        elseif ($null -ne $valeur) { [void]$morceaux.Add([string]$valeur) }
    }
    $morceaux -join ' '
}

function Get-SanteNomPaquet {
    [CmdletBinding()]
    param($Evenement)
    foreach ($prop in @($Evenement.Properties)) {
        if ($null -eq $prop) { continue }
        $valeur = $prop.Value
        if ($null -eq $valeur) { $valeur = $prop }
        $texte = [string]$valeur
        if ($texte -match 'Package|KB\d|_for_') { return $texte }
    }
    'paquet non nommé'
}

function Get-SanteEchecsPaquets {
    [CmdletBinding()]
    param()
    try {
        $evenements = @(Get-SanteWinEvent -Journal 'Setup' -Fournisseur @('Microsoft-Windows-Servicing') -Identifiant @(3) -Heures (14 * 24) -Max 40)
        $lignes = New-Object System.Collections.Generic.List[object]
        foreach ($evenement in $evenements) {
            if ($null -eq $evenement) { continue }
            $blob = Get-SanteTexteEvenement -Evenement $evenement
            $nom = Get-SanteNomPaquet -Evenement $evenement
            $hresult = Format-SanteHresult -Texte $blob
            if (-not $hresult) { $hresult = 'HRESULT non indiqué' }
            $extrait = $blob
            if ($extrait.Length -gt 400) { $extrait = $extrait.Substring(0, 400) }
            $message = $nom + '. ' + $hresult + '. ' + $extrait
            [void]$lignes.Add((New-SanteRow -Controle 'ÉchecsPaquets' -Etat 'Erreur' -Message $message))
        }
        if ($lignes.Count -eq 0) {
            return New-SanteRow -Controle 'ÉchecsPaquets' -Etat 'OK' -Message 'Journal Setup, 14 jours : aucun événement 3 de Microsoft-Windows-Servicing.'
        }
        $lignes.ToArray()
    }
    catch {
        New-SanteRow -Controle 'ÉchecsPaquets' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteCompteursDisque {
    [CmdletBinding()]
    param()
    $porte = Get-SantePorteAdmin -Controle 'CompteursDisque'
    if ($null -ne $porte) { return $porte }
    try {
        $disques = @(Get-PhysicalDisk -ErrorAction Stop | Where-Object { $null -ne $_ })
        if ($disques.Count -eq 0) {
            return New-SanteRow -Controle 'CompteursDisque' -Etat 'NonExécuté' -Message 'Aucun disque physique.'
        }
        $etats = New-Object System.Collections.Generic.List[string]
        $textes = New-Object System.Collections.Generic.List[string]
        foreach ($disque in $disques) {
            try { $compteur = Get-StorageReliabilityCounter -PhysicalDisk $disque -ErrorAction Stop }
            catch { $compteur = $null }
            if ($null -eq $compteur) { continue }
            $etat = 'OK'
            $lectures = $compteur.ReadErrorsUncorrected
            $ecritures = $compteur.WriteErrorsUncorrected
            $predit = ([string]$disque.HealthStatus -eq 'Unhealthy')
            if ($compteur.PSObject.Properties['PredictFailure'] -and $compteur.PredictFailure) { $predit = $true }
            if (($null -ne $lectures -and [int64]$lectures -gt 0) -or ($null -ne $ecritures -and [int64]$ecritures -gt 0) -or $predit) {
                $etat = 'Erreur'
            }
            elseif ($null -ne $compteur.Wear -and [double]$compteur.Wear -gt 80) {
                $etat = 'Attention'
            }
            [void]$etats.Add($etat)
            $usure = 'n/d'
            if ($null -ne $compteur.Wear) { $usure = Format-SanteNombre -Nombre ([double]$compteur.Wear) }
            $temperature = 'n/d'
            if ($null -ne $compteur.Temperature) { $temperature = Format-SanteNombre -Nombre ([double]$compteur.Temperature) }
            if ($etat -eq 'OK') {
                [void]$textes.Add('usure ' + $usure + ', température ' + $temperature)
            }
            else {
                [void]$textes.Add([string]$disque.FriendlyName + ' : usure ' + $usure + ', température ' + $temperature + ', lectures non corrigées ' + [string]$lectures + ', écritures non corrigées ' + [string]$ecritures + ', santé ' + [string]$disque.HealthStatus)
            }
        }
        if ($etats.Count -eq 0) {
            return New-SanteRow -Controle 'CompteursDisque' -Etat 'NonExécuté' -Message 'Compteurs de fiabilité non exposés.'
        }
        $pire = Get-SantePireEtat -Etats $etats.ToArray()
        if ($pire -eq 'OK') {
            $message = [string]$etats.Count + ' disque(s), aucune erreur non corrigée, aucun échec prédit. ' + ($textes -join ' ; ')
        }
        else {
            $message = $textes -join ' | '
        }
        New-SanteRow -Controle 'CompteursDisque' -Etat $pire -Message $message
    }
    catch {
        New-SanteRow -Controle 'CompteursDisque' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteJournalDisque {
    [CmdletBinding()]
    param()
    try {
        $fournisseurs = @('NTFS', 'Ntfs', 'Microsoft-Windows-Ntfs', 'disk', 'stornvme', 'storahci')
        $evenements = @(Get-SanteWinEvent -Journal 'System' -Fournisseur $fournisseurs -Niveau @(1, 2) -Heures (14 * 24) -Max 40)
        $n = 0
        $extraits = New-Object System.Collections.Generic.List[string]
        foreach ($evenement in $evenements) {
            if ($null -eq $evenement) { continue }
            $n++
            if ($extraits.Count -lt 6) {
                [void]$extraits.Add([string]$evenement.ProviderName + ' ' + [string]$evenement.Id)
            }
        }
        if ($n -eq 0) {
            return New-SanteRow -Controle 'JournalDisque' -Etat 'OK' -Message 'Aucune erreur NTFS, disk, stornvme ou storahci sur 14 jours.'
        }
        New-SanteRow -Controle 'JournalDisque' -Etat 'Erreur' -Message ('Erreurs disque : ' + [string]$n + '. ' + ($extraits -join ' ; '))
    }
    catch {
        New-SanteRow -Controle 'JournalDisque' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Test-SanteWheaNonCorrige {
    [CmdletBinding()]
    param([string]$Texte, $Niveau)
    if ($Texte -match '(?i)uncorrected|not corrected|non[ -]corrig') { return $true }
    if ($Texte -match '(?i)\bfatal\b') { return $true }
    if ([string]$Niveau -eq '1') { return $true }
    $false
}

function Get-SanteWhea {
    [CmdletBinding()]
    param()
    try {
        $evenements = @(Get-SanteWinEvent -Journal 'System' -Fournisseur @('Microsoft-Windows-WHEA-Logger') -Heures (30 * 24) -Max 40)
        $etat = 'OK'
        $n = 0
        $extraits = New-Object System.Collections.Generic.List[string]
        foreach ($evenement in $evenements) {
            if ($null -eq $evenement) { continue }
            $n++
            $texte = [string]$evenement.Message
            if (Test-SanteWheaNonCorrige -Texte $texte -Niveau $evenement.Level) { $etat = 'Erreur' }
            elseif ($etat -ne 'Erreur') { $etat = 'Attention' }
            if ($extraits.Count -lt 4) { [void]$extraits.Add($texte) }
        }
        if ($n -eq 0) {
            return New-SanteRow -Controle 'WHEA' -Etat 'OK' -Message 'Aucun événement WHEA sur 30 jours.'
        }
        $message = 'WHEA : ' + [string]$n + '. ' + (($extraits | ForEach-Object { if ($_.Length -gt 180) { $_.Substring(0, 180) } else { $_ } }) -join ' | ')
        New-SanteRow -Controle 'WHEA' -Etat $etat -Message $message
    }
    catch {
        New-SanteRow -Controle 'WHEA' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteCitationsCrash {
    [CmdletBinding()]
    param([string]$Texte)
    $cites = New-Object System.Collections.Generic.List[string]
    if ([string]::IsNullOrWhiteSpace($Texte)) { return '' }
    $fichiers = [regex]::Matches($Texte, '(?i)[A-Za-z0-9_.\-]+\.sys\b')
    $vus = @{}
    foreach ($fichier in @($fichiers)) {
        $nom = [string]$fichier.Value
        if ($vus.ContainsKey($nom.ToLower())) { continue }
        $vus[$nom.ToLower()] = $true
        [void]$cites.Add($nom)
    }
    foreach ($code in @('0xD1', '0x9F', '0x116', '0x124', '0x9C', '0x1A')) {
        $motif = '(?i)' + [regex]::Escape($code) + '\b'
        if ($Texte -match $motif) { [void]$cites.Add($code) }
    }
    $cites -join ', '
}

function Get-SanteArrets {
    [CmdletBinding()]
    param()
    try {
        $brutaux = @(Get-SanteWinEvent -Journal 'System' -Fournisseur @('Microsoft-Windows-Kernel-Power', 'Kernel-Power') -Identifiant @(41) -Heures (30 * 24) -Max 40)
        $bleus = @(Get-SanteWinEvent -Journal 'System' -Fournisseur @('Microsoft-Windows-WER-SystemErrorReporting', 'WER-SystemErrorReporting') -Identifiant @(1001) -Heures (30 * 24) -Max 40)
        $n41 = @($brutaux | Where-Object { $null -ne $_ }).Count
        $n1001 = @($bleus | Where-Object { $null -ne $_ }).Count
        $nDump = 0
        $dossier = 'C:\Windows\Minidump'
        if (Test-Path -LiteralPath $dossier -ErrorAction Stop) {
            $fichiers = @(Get-ChildItem -LiteralPath $dossier -Filter '*.dmp' -ErrorAction Stop)
            $seuil = (Get-Date).AddDays(-30)
            foreach ($fichier in $fichiers) {
                if ($null -eq $fichier) { continue }
                if ($fichier.LastWriteTime -ge $seuil) { $nDump++ }
            }
        }
        $citations = New-Object System.Collections.Generic.List[string]
        foreach ($evenement in @($brutaux + $bleus)) {
            if ($null -eq $evenement) { continue }
            $cite = Get-SanteCitationsCrash -Texte ([string]$evenement.Message)
            if ($cite) { [void]$citations.Add($cite) }
        }
        $base = 'Kernel-Power 41 : ' + [string]$n41 + '. WER 1001 : ' + [string]$n1001 + '. Minidumps : ' + [string]$nDump + '.'
        if ($citations.Count -gt 0) { $base = $base + ' ' + ($citations -join ' ; ') }
        if ($n1001 -gt 0 -or $nDump -gt 0 -or $n41 -ge 2) {
            return New-SanteRow -Controle 'Arrêts' -Etat 'Erreur' -Message $base
        }
        if ($n41 -eq 1) {
            return New-SanteRow -Controle 'Arrêts' -Etat 'Attention' -Message ('Un Kernel-Power 41 isolé. ' + $base)
        }
        New-SanteRow -Controle 'Arrêts' -Etat 'OK' -Message 'Aucun Kernel-Power 41, aucun WER 1001, aucun minidump sur 30 jours.'
    }
    catch {
        New-SanteRow -Controle 'Arrêts' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SantePiloteGraphique {
    [CmdletBinding()]
    param()
    try {
        $affichage = @(Get-SanteWinEvent -Journal 'System' -Fournisseur @('Display') -Identifiant @(4101) -Heures (30 * 24) -Max 40)
        $n = @($affichage | Where-Object { $null -ne $_ }).Count
        $records = @(Get-CimInstance -ClassName Win32_ReliabilityRecords -ErrorAction Stop | Where-Object { $null -ne $_ })
        $seuil = (Get-Date).AddDays(-30)
        foreach ($record in $records) {
            $source = [string]$record.SourceName
            $id = 0
            try { $id = [int]$record.EventIdentifier } catch { $id = 0 }
            if ($source -ne 'LiveKernelEvent' -or $id -ne 141) { continue }
            $compter = $true
            if ($record.TimeGenerated) {
                try { if ([datetime]$record.TimeGenerated -lt $seuil) { $compter = $false } }
                catch { $null = $_.Exception.Message }
            }
            if ($compter) { $n++ }
        }
        if ($n -ge 2) { $etat = 'Erreur' }
        elseif ($n -eq 1) { $etat = 'Attention' }
        else { $etat = 'OK' }
        if ($etat -eq 'OK') {
            $message = 'Aucun événement Display 4101 ni LiveKernelEvent 141 sur 30 jours.'
        }
        else {
            $message = 'Display 4101 et LiveKernelEvent 141 : ' + [string]$n + ' occurrence(s) sur 30 jours.'
        }
        New-SanteRow -Controle 'PiloteGraphique' -Etat $etat -Message $message
    }
    catch {
        New-SanteRow -Controle 'PiloteGraphique' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteNombreEvenements {
    [CmdletBinding()]
    param($Evenements)
    @($Evenements | Where-Object { $null -ne $_ }).Count
}

function Get-SantePiloteNonCharge {
    [CmdletBinding()]
    param()
    try {
        $pnp = @(Get-SanteWinEvent -Journal 'System' -Fournisseur @('Microsoft-Windows-Kernel-PnP', 'Kernel-PnP') -Identifiant @(219) -Heures (14 * 24) -Max 40)
        $scm = @(Get-SanteWinEvent -Journal 'System' -Fournisseur @('Service Control Manager') -Identifiant @(7000, 7026) -Heures (14 * 24) -Max 40)
        $n = (Get-SanteNombreEvenements $pnp) + (Get-SanteNombreEvenements $scm)
        if ($n -eq 0) {
            return New-SanteRow -Controle 'PiloteNonChargé' -Etat 'OK' -Message 'Aucun Kernel-PnP 219 ni Service Control Manager 7000 ou 7026 sur 14 jours.'
        }
        New-SanteRow -Controle 'PiloteNonChargé' -Etat 'Erreur' -Message ('Pilotes non chargés : ' + [string]$n + ' événement(s).')
    }
    catch {
        New-SanteRow -Controle 'PiloteNonChargé' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SantePiloteBloque {
    [CmdletBinding()]
    param()
    try {
        $evenements = @(Get-SanteWinEvent -Journal 'Microsoft-Windows-CodeIntegrity/Operational' -Identifiant @(3033, 3034, 3076, 3077, 3089) -Heures (30 * 24) -Max 40)
        $n = Get-SanteNombreEvenements $evenements
        if ($n -eq 0) {
            return New-SanteRow -Controle 'PiloteBloqué' -Etat 'OK' -Message 'Aucun pilote bloqué (événements 3033, 3034, 3076, 3077, 3089) sur 30 jours.'
        }
        New-SanteRow -Controle 'PiloteBloqué' -Etat 'Erreur' -Message ('Pilotes bloqués : ' + [string]$n + ' événement(s) Code Integrity.')
    }
    catch {
        New-SanteRow -Controle 'PiloteBloqué' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteFiabilite {
    [CmdletBinding()]
    param()
    try {
        $mesures = @(Get-CimInstance -ClassName Win32_ReliabilityStabilityMetrics -ErrorAction Stop | Where-Object { $null -ne $_ })
        if ($mesures.Count -eq 0) {
            return New-SanteRow -Controle 'Fiabilité' -Etat 'NonExécuté' -Message 'Indice de fiabilité absent.'
        }
        $recente = $null
        foreach ($mesure in $mesures) {
            if ($null -eq $recente) { $recente = $mesure; continue }
            try {
                if ([datetime]$mesure.TimeGenerated -gt [datetime]$recente.TimeGenerated) { $recente = $mesure }
            }
            catch { $null = $_.Exception.Message }
        }
        if ($null -eq $recente -or $null -eq $recente.SystemStabilityIndex) {
            return New-SanteRow -Controle 'Fiabilité' -Etat 'NonExécuté' -Message 'Indice de fiabilité illisible.'
        }
        $indice = [double]$recente.SystemStabilityIndex
        $message = 'Indice ' + (Format-SanteNombre -Nombre $indice) + '.'
        if ($indice -lt 5) {
            return New-SanteRow -Controle 'Fiabilité' -Etat 'Attention' -Message $message
        }
        New-SanteRow -Controle 'Fiabilité' -Etat 'OK' -Message $message
    }
    catch {
        New-SanteRow -Controle 'Fiabilité' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteTemperatures {
    [CmdletBinding()]
    param()
    $lectures = New-Object System.Collections.Generic.List[string]
    try {
        foreach ($zone in @(Get-CimInstance -Namespace 'root\wmi' -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop)) {
            if ($null -eq $zone -or $null -eq $zone.CurrentTemperature) { continue }
            $celsius = ([double]$zone.CurrentTemperature / 10) - 273.15
            if ($celsius -lt -20 -or $celsius -gt 150) { continue }
            [void]$lectures.Add([string]$zone.InstanceName + ' ' + (Format-SanteNombre -Nombre $celsius) + ' °C')
        }
    }
    catch { $null = $_.Exception.Message }
    try {
        foreach ($ventilateur in @(Get-CimInstance -ClassName Win32_Fan -ErrorAction Stop)) {
            if ($null -eq $ventilateur -or $null -eq $ventilateur.DesiredSpeed) { continue }
            if ([int]$ventilateur.DesiredSpeed -le 0) { continue }
            [void]$lectures.Add('Ventilateur ' + [string]$ventilateur.Name + ' ' + [string]$ventilateur.DesiredSpeed + ' tr/min')
        }
    }
    catch { $null = $_.Exception.Message }
    try {
        foreach ($sonde in @(Get-CimInstance -ClassName Win32_TemperatureProbe -ErrorAction Stop)) {
            if ($null -eq $sonde -or $null -eq $sonde.CurrentReading) { continue }
            if ([int]$sonde.CurrentReading -le 0) { continue }
            [void]$lectures.Add('Sonde ' + [string]$sonde.Name + ' ' + [string]$sonde.CurrentReading)
        }
    }
    catch { $null = $_.Exception.Message }
    if ($lectures.Count -eq 0) {
        return New-SanteRow -Controle 'Températures' -Etat 'NonExécuté' -Message 'aucune sonde exposée'
    }
    New-SanteRow -Controle 'Températures' -Etat 'OK' -Message ($lectures -join ' ; ')
}

function Get-SanteVerdictSfc {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Texte)
    if ([string]::IsNullOrWhiteSpace($Texte)) { return 'NonExécuté' }
    if ($Texte -match '(?i)did not find any integrity violations|n.a trouv. aucune violation|aucune violation d.int.grit') {
        return 'OK'
    }
    if ($Texte -match '(?i)found integrity violations|found corrupt files|corrupt file|a trouv. des violations|fichiers endommag|fichier(s)? endommag|fichier corrompu') {
        return 'Erreur'
    }
    'NonExécuté'
}

function Invoke-SanteProcess {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Fichier,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Arguments,
        [int]$Millisecondes = 600000
    )
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $Fichier
    $info.Arguments = $Arguments
    $info.UseShellExecute = $false
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.CreateNoWindow = $true
    try {
        $encodage = [Console]::OutputEncoding
        if ($encodage) {
            $info.StandardOutputEncoding = $encodage
            $info.StandardErrorEncoding = $encodage
        }
    }
    catch { $null = $_.Exception.Message }
    $processus = New-Object System.Diagnostics.Process
    $processus.StartInfo = $info
    $demarre = $processus.Start()
    if (-not $demarre) { throw 'Processus non démarré.' }
    $sortie = $processus.StandardOutput.ReadToEndAsync()
    $erreur = $processus.StandardError.ReadToEndAsync()
    if ($Millisecondes -lt 1000) { $Millisecondes = 1000 }
    $fini = $processus.WaitForExit($Millisecondes)
    if (-not $fini) {
        try { $processus.Kill() } catch { $null = $_.Exception.Message }
        try { $null = $processus.WaitForExit(2000) } catch { $null = $_.Exception.Message }
        throw ('Délai dépassé (' + [string]$Millisecondes + ' ms).')
    }
    $sortie.Wait()
    $erreur.Wait()
    [string]$sortie.Result + "`r`n" + [string]$erreur.Result
}

function Read-SanteAjout {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Chemin,
        [int64]$Depart = 0
    )
    if (-not (Test-Path -LiteralPath $Chemin -ErrorAction Stop)) { return '' }
    $flux = New-Object System.IO.FileStream($Chemin, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        $marque = New-Object byte[] 2
        $lus = $flux.Read($marque, 0, 2)
        $unicode = ($lus -eq 2 -and $marque[0] -eq 255 -and $marque[1] -eq 254)
        if ($unicode) { $encodage = [Text.Encoding]::Unicode } else { $encodage = [Text.Encoding]::UTF8 }
        if ($Depart -lt 0) { $Depart = 0 }
        if ($unicode -and (($Depart % 2) -ne 0)) { $Depart = $Depart - 1 }
        if ($Depart -gt $flux.Length) { return '' }
        $flux.Position = $Depart
        $taille = [int]($flux.Length - $flux.Position)
        if ($taille -le 0) { return '' }
        $reste = New-Object byte[] $taille
        [void]$flux.Read($reste, 0, $taille)
        $encodage.GetString($reste)
    }
    finally {
        $flux.Dispose()
    }
}

function Get-SanteFichiersProteges {
    [CmdletBinding()]
    param([string]$JournalCbs = 'C:\Windows\Logs\CBS\CBS.log')
    $porte = Get-SantePorteAdmin -Controle 'FichiersProtégés'
    if ($null -ne $porte) { return $porte }
    try {
        $taille = 0L
        if (Test-Path -LiteralPath $JournalCbs -ErrorAction SilentlyContinue) {
            $taille = [int64](Get-Item -LiteralPath $JournalCbs -ErrorAction Stop).Length
        }
        $exe = 'sfc.exe'
        if ($env:SystemRoot) {
            $candidat = Join-Path $env:SystemRoot 'System32\sfc.exe'
            if (Test-Path -LiteralPath $candidat -ErrorAction SilentlyContinue) { $exe = $candidat }
        }
        $texte = [string](Invoke-SanteProcess -Fichier $exe -Arguments '/verifyonly')
        try { $texte = $texte + "`r`n" + [string](Read-SanteAjout -Chemin $JournalCbs -Depart $taille) }
        catch { $null = $_.Exception.Message }
        $verdict = Get-SanteVerdictSfc -Texte $texte
        $affiche = $texte.Trim()
        if ($affiche.Length -gt 800) { $affiche = $affiche.Substring($affiche.Length - 800) }
        if (-not $affiche) { $affiche = 'Texte de sfc vide.' }
        New-SanteRow -Controle 'FichiersProtégés' -Etat $verdict -Message $affiche
    }
    catch {
        New-SanteRow -Controle 'FichiersProtégés' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteEtatPaquets {
    [CmdletBinding()]
    param()
    $porte = Get-SantePorteAdmin -Controle 'ÉtatPaquets'
    if ($null -ne $porte) { return $porte }
    try {
        $reboot = Test-SanteCleRedemarrage
        $paquets = @(Get-WindowsPackage -Online -ErrorAction Stop | Where-Object { $null -ne $_ })
        if ($paquets.Count -eq 0) {
            return New-SanteRow -Controle 'ÉtatPaquets' -Etat 'NonExécuté' -Message 'Liste de paquets vide.'
        }
        $erreurs = New-Object System.Collections.Generic.List[string]
        $attentions = New-Object System.Collections.Generic.List[string]
        foreach ($paquet in $paquets) {
            $etat = [string]$paquet.PackageState
            if ($etat -eq 'Superseded') { continue }
            $nom = [string]$paquet.PackageName
            if ($etat -eq 'PartiallyInstalled') {
                [void]$erreurs.Add($nom + ' PartiallyInstalled')
            }
            elseif ($etat -eq 'InstallPending' -or $etat -eq 'UninstallPending') {
                if ($reboot) { [void]$attentions.Add($nom + ' ' + $etat + ', redémarrage en attente') }
                else { [void]$erreurs.Add($nom + ' ' + $etat) }
            }
        }
        if ($erreurs.Count -gt 0) {
            return New-SanteRow -Controle 'ÉtatPaquets' -Etat 'Erreur' -Message (($erreurs | Select-Object -First 8) -join ' ; ')
        }
        if ($attentions.Count -gt 0) {
            return New-SanteRow -Controle 'ÉtatPaquets' -Etat 'Attention' -Message (($attentions | Select-Object -First 8) -join ' ; ')
        }
        New-SanteRow -Controle 'ÉtatPaquets' -Etat 'OK' -Message 'Aucun paquet partiel ou en attente. Les paquets Superseded sont ignorés.'
    }
    catch {
        New-SanteRow -Controle 'ÉtatPaquets' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Get-SanteRapportBatterie {
    [CmdletBinding()]
    param()
    try {
        $dest = Join-Path $env:TEMP 'sante-battery-report.html'
        $exe = 'powercfg.exe'
        if ($env:SystemRoot) {
            $candidat = Join-Path $env:SystemRoot 'System32\powercfg.exe'
            if (Test-Path -LiteralPath $candidat -ErrorAction SilentlyContinue) { $exe = $candidat }
        }
        $arguments = '/batteryreport /output "' + $dest + '"'
        $texte = [string](Invoke-SanteProcess -Fichier $exe -Arguments $arguments)
        if (Test-Path -LiteralPath $dest -ErrorAction SilentlyContinue) {
            return New-SanteRow -Controle 'RapportBatterie' -Etat 'OK' -Message ('Rapport : ' + $dest)
        }
        if ($texte -match '(?i)([A-Za-z]:\\[^"\r\n]+\.html)') {
            return New-SanteRow -Controle 'RapportBatterie' -Etat 'OK' -Message ('Rapport : ' + $Matches[1])
        }
        $affiche = $texte.Trim()
        if (-not $affiche) { $affiche = 'Rapport de batterie absent.' }
        New-SanteRow -Controle 'RapportBatterie' -Etat 'NonExécuté' -Message $affiche
    }
    catch {
        New-SanteRow -Controle 'RapportBatterie' -Etat 'NonExécuté' -Message ([string]$_.Exception.Message)
    }
}

function Test-SanteFichierScript {
    [CmdletBinding()]
    param([string]$Chemin)
    if (-not $Chemin) { return $false }
    if (-not (Test-Path -LiteralPath $Chemin -ErrorAction SilentlyContinue)) { return $false }
    $contenu = [IO.File]::ReadAllText($Chemin)
    $contenu.Contains('function Invoke-SantePc')
}

function Copy-SanteScriptToTemp {
    [CmdletBinding()]
    param()
    $dest = Join-Path $env:TEMP 'sante-pc.ps1'
    $sources = New-Object System.Collections.Generic.List[string]
    if ($PSCommandPath) { [void]$sources.Add([string]$PSCommandPath) }
    $fichierFonction = [string]$MyInvocation.MyCommand.ScriptBlock.File
    if ($fichierFonction) { [void]$sources.Add($fichierFonction) }
    foreach ($source in $sources) {
        if (Test-SanteFichierScript -Chemin $source) {
            Copy-Item -LiteralPath $source -Destination $dest -Force
            return $dest
        }
    }
    foreach ($portee in @(1, 2, 3, 'Global', 'Script')) {
        try { $variable = Get-Variable -Name 'bytes' -Scope $portee -ErrorAction SilentlyContinue }
        catch { $variable = $null }
        if ($null -eq $variable -or $null -eq $variable.Value) { continue }
        if (-not ($variable.Value -is [byte[]])) { continue }
        $texte = [Text.Encoding]::UTF8.GetString($variable.Value).TrimStart([char]0xFEFF)
        if ($texte.Contains('function Invoke-SantePc')) {
            $encodage = New-Object System.Text.UTF8Encoding $true
            [IO.File]::WriteAllText($dest, $texte, $encodage)
            return $dest
        }
    }
    throw 'Source du script introuvable.'
}

function Start-SanteElevation {
    [CmdletBinding()]
    param($Options)
    $etat = $null
    try {
        $dest = Copy-SanteScriptToTemp
        try { Unblock-File -LiteralPath $dest -ErrorAction Stop }
        catch { $null = $_.Exception.Message }
        $exe = 'powershell.exe'
        if ($env:SystemRoot) {
            $candidat = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
            if (Test-Path -LiteralPath $candidat -ErrorAction SilentlyContinue) { $exe = $candidat }
        }
        $etat = Publish-SanteEnvironnementEnfant -Options $Options
        $arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $dest + '" Complete -DejaRelance'
        if ($null -ne $Options -and $Options.NoUpload) {
            $arguments = $arguments + ' -NoUpload'
        }
        elseif ($null -ne $Options -and $Options.Upload) {
            $arguments = $arguments + ' -Upload'
        }
        if ($null -ne $Options -and $Options.Label) {
            $propre = ([string]$Options.Label) -replace '["\r\n]', ''
            if ($propre) { $arguments = $arguments + ' -Label "' + $propre + '"' }
        }
        if ($null -ne $Options -and $Options.Deep) { $arguments = $arguments + ' -Deep' }
        if ($null -ne $Options -and $Options.ScheduleMemoryTest) { $arguments = $arguments + ' -ScheduleMemoryTest' }
        Start-Process -FilePath $exe -ArgumentList $arguments -Verb RunAs
        $true
    }
    catch {
        $false
    }
    finally {
        Restore-SanteEnvironnementEnfant -Etat $etat
    }
}

function Protect-SanteMessage {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Message)
    $texte = [string]$Message
    if ($env:USERPROFILE) {
        $texte = $texte.Replace([string]$env:USERPROFILE, 'C:\Users\<user>')
    }
    if ($env:TEMP) {
        $texte = $texte.Replace([string]$env:TEMP, 'TEMP')
    }
    if ($env:USERNAME) {
        $nom = [regex]::Escape([string]$env:USERNAME)
        $texte = [regex]::Replace($texte, '(?i)(?<=\\)' + $nom + '(?=\\)', '<user>')
    }
    $texte = [regex]::Replace($texte, '(?i)[A-Za-z]:\\Users\\[^\\]+\\', 'C:\Users\<user>\')
    $texte = [regex]::Replace($texte, '(?i)[A-Za-z]:\\[^"\r\n]*sante-battery-report\.html', 'TEMP\sante-battery-report.html')
    $nomMachine = [string][Environment]::GetEnvironmentVariable('COMPUTER' + 'NAME')
    if ($nomMachine.Length -ge 4) {
        $texte = [regex]::Replace($texte, '(?i)\b' + [regex]::Escape($nomMachine) + '\b', 'PC')
    }
    $texte
}

function Get-SanteHorodatageLocal {
    [CmdletBinding()]
    param()
    [datetimeoffset]::Now.ToString('yyyy-MM-ddTHH:mm:sszzz', [Globalization.CultureInfo]::InvariantCulture)
}

function Get-SanteSha256Texte {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Texte)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $octets = [Text.Encoding]::UTF8.GetBytes($Texte)
        $empreinte = $sha.ComputeHash($octets)
    }
    finally {
        $sha.Dispose()
    }
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($octet in $empreinte) {
        [void]$parts.Add($octet.ToString('x2'))
    }
    -join $parts.ToArray()
}

function Test-SanteMatiereGenerique {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Valeur)
    if (-not $Valeur) { return $true }
    $texte = $Valeur.Trim().ToUpperInvariant()
    if (-not $texte) { return $true }
    $connus = @(
        'TO BE FILLED BY O.E.M.',
        'TO BE FILLED BY O.E.M',
        'DEFAULT STRING',
        'NONE',
        'NOT SPECIFIED',
        'SYSTEM SERIAL NUMBER',
        'CHASSIS SERIAL NUMBER',
        '0'
    )
    foreach ($connu in $connus) {
        if ($texte -eq $connu) { return $true }
    }
    $hex = $texte -replace '[^0-9A-F]', ''
    if (-not $hex) { return $true }
    if ($hex -match '^(0+|F+)$') { return $true }
    $false
}

function Get-SanteMachineId {
    [CmdletBinding()]
    param()
    $uuid = ''
    try {
        $produit = Get-CimInstance -ClassName Win32_ComputerSystemProduct -ErrorAction Stop
        foreach ($item in @($produit)) {
            if ($null -eq $item) { continue }
            if ($item.UUID) { $uuid = [string]$item.UUID }
        }
    }
    catch { $null = $_.Exception.Message }
    $matiere = ''
    if (-not (Test-SanteMatiereGenerique -Valeur $uuid)) {
        $matiere = $uuid.Trim().ToUpperInvariant()
    }
    else {
        $serie = ''
        try {
            $biosCim = Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop
            foreach ($item in @($biosCim)) {
                if ($null -eq $item) { continue }
                if ($item.SerialNumber) { $serie = [string]$item.SerialNumber }
            }
        }
        catch { $null = $_.Exception.Message }
        if (-not (Test-SanteMatiereGenerique -Valeur $serie)) {
            $matiere = $serie.Trim().ToUpperInvariant()
        }
    }
    if ($matiere) {
        return [pscustomobject]@{
            machineId     = (Get-SanteSha256Texte -Texte $matiere)
            machineIdWeak = $false
        }
    }
    $modele = ''
    $biosVersion = ''
    $windows = ''
    if ($null -ne $script:SanteIdentity) {
        $modele = [string]$script:SanteIdentity.model
        $biosVersion = [string]$script:SanteIdentity.bios
        $windows = [string]$script:SanteIdentity.windows
    }
    $faible = 'weak|' + $modele + '|' + $biosVersion + '|' + $windows
    [pscustomobject]@{
        machineId     = (Get-SanteSha256Texte -Texte $faible)
        machineIdWeak = $true
    }
}

function Get-SanteOptions {
    [CmdletBinding()]
    param([string[]]$Arguments)
    $passe = 'Rapide'
    $jeton = $null
    $jetonEnv = $false
    $noUpload = $false
    $upload = $false
    $label = $null
    $labelEnv = $false
    $launch = $null
    $launchEnv = $false
    if ($env:SANTE_PASSE -match '^(?i)complete$') { $passe = 'Complete' }
    if ($env:SANTE_PASSE -match '^(?i)rapide$') { $passe = 'Rapide' }
    if ($env:SANTE_TOKEN) {
        $jeton = [string]$env:SANTE_TOKEN
        $jetonEnv = $true
    }
    if ($env:SANTE_NO_UPLOAD -eq '1') { $noUpload = $true }
    if ($env:SANTE_UPLOAD -eq '1') { $upload = $true }
    if ($env:SANTE_ENVOI -eq '1') { $upload = $true }
    if ($env:SANTE_LABEL) {
        $label = [string]$env:SANTE_LABEL
        $labelEnv = $true
    }
    if ($env:SANTE_LAUNCH) {
        $launch = [string]$env:SANTE_LAUNCH
        $launchEnv = $true
    }
    $deep = $false
    $memoire = $false
    if ($env:SANTE_DEEP -eq '1') { $deep = $true }
    if ($env:SANTE_SCHEDULE_MEMORY_TEST -eq '1') { $memoire = $true }
    $liste = @($Arguments)
    $index = 0
    while ($index -lt $liste.Count) {
        $texte = [string]$liste[$index]
        if ($texte -match '^(?i)complete$') { $passe = 'Complete' }
        elseif ($texte -match '^(?i)rapide$') { $passe = 'Rapide' }
        elseif ($texte -eq '-DejaRelance') { $env:SANTE_RELAUNCHED = '1' }
        elseif ($texte -eq '-NoUpload') { $noUpload = $true }
        elseif ($texte -eq '-Upload') { $upload = $true }
        elseif ($texte -eq '-Token') {
            $index = $index + 1
            if (($index -lt $liste.Count) -and (-not $jetonEnv)) { $jeton = [string]$liste[$index] }
        }
        elseif ($texte -eq '-Label') {
            $index = $index + 1
            if (($index -lt $liste.Count) -and (-not $labelEnv)) { $label = [string]$liste[$index] }
        }
        elseif ($texte -eq '-Launch') {
            $index = $index + 1
            if (($index -lt $liste.Count) -and (-not $launchEnv)) { $launch = [string]$liste[$index] }
        }
        elseif ($texte -eq '-Deep') { $deep = $true }
        elseif ($texte -eq '-ScheduleMemoryTest') { $memoire = $true }
        elseif ($texte -eq '-TokenFile') {
            $index = $index + 1
            if ($index -lt $liste.Count) {
                $cheminJeton = [string]$liste[$index]
                if ((-not $jeton) -and $cheminJeton -and (Test-Path -LiteralPath $cheminJeton)) {
                    try {
                        $jeton = [IO.File]::ReadAllText($cheminJeton).Trim()
                        Remove-Item -LiteralPath $cheminJeton -Force -ErrorAction SilentlyContinue
                    }
                    catch { $null = $_.Exception.Message }
                }
            }
        }
        $index = $index + 1
    }
    if ($null -ne $label) {
        $label = $label.Trim()
        if ($label.Length -gt 80) { $label = $label.Substring(0, 80) }
        if (-not $label) { $label = $null }
    }
    if ($null -ne $launch) {
        $launch = $launch.Trim()
        if (-not $launch) { $launch = $null }
    }
    if ($noUpload) { $upload = $false }
    elseif ($launch) { $upload = $true }
    [pscustomobject]@{
        Passe    = $passe
        Token    = $jeton
        NoUpload = [bool]$noUpload
        Upload   = [bool]$upload
        Label              = $label
        Launch             = $launch
        Deep               = [bool]$deep
        ScheduleMemoryTest = [bool]$memoire
    }
}

function Get-SantePasseDemandee {
    [CmdletBinding()]
    param([string[]]$Arguments)
    (Get-SanteOptions -Arguments $Arguments).Passe
}

function Get-SanteApercuJeton {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Jeton)
    $texte = [string]$Jeton
    if ($texte -match '^(spc_[A-Za-z0-9_-]{4})') {
        return ($Matches[1] + [string][char]0x2026)
    }
    if ($texte.Length -ge 8) { return ($texte.Substring(0, 8) + [string][char]0x2026) }
    'spc_' + [string][char]0x2026
}

function Get-SanteDelai {
    [CmdletBinding()]
    param([int]$Valeur = 0)
    if ($Valeur -gt 0) { return $Valeur }
    if ($script:SanteDelaiMs -and [int]$script:SanteDelaiMs -gt 0) { return [int]$script:SanteDelaiMs }
    15000
}

function Invoke-SanteBorne {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][scriptblock]$Action,
        [int]$Millisecondes = 15000,
        [object[]]$Argument = @()
    )
    if ($Millisecondes -lt 1000) { $Millisecondes = 1000 }
    if ($script:SanteSansDelai) {
        if (@($Argument).Count -gt 0) { return (& $Action @Argument) }
        return (& $Action)
    }
    $ps = [powershell]::Create()
    try {
        $null = $ps.AddScript($Action.ToString())
        foreach ($argument in @($Argument)) {
            $null = $ps.AddArgument($argument)
        }
        $handle = $ps.BeginInvoke()
        $fini = $handle.AsyncWaitHandle.WaitOne($Millisecondes)
        if (-not $fini) {
            try { $ps.Stop() } catch { $null = $_.Exception.Message }
            throw ('Délai dépassé (' + [string]$Millisecondes + ' ms).')
        }
        $sortie = @()
        try { $sortie = @($ps.EndInvoke($handle)) }
        catch { throw }
        if ($ps.HadErrors -and $sortie.Count -eq 0) {
            $msg = 'Collecte en échec.'
            foreach ($err in @($ps.Streams.Error)) {
                if ($null -eq $err) { continue }
                $msg = [string]$err
                break
            }
            throw $msg
        }
        if ($sortie.Count -eq 0) { return $null }
        return $sortie[0]
    }
    finally {
        $ps.Dispose()
    }
}

function ConvertTo-SanteSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Id,
        [Parameter(Mandatory = $true)][string]$Title,
        [Parameter(Mandatory = $true)][ValidateSet('ok', 'warning', 'critical', 'info', 'skipped')][string]$Status,
        $Score = $null,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Summary,
        [string[]]$Recommendations = @(),
        $Metrics = @(),
        $Tables = @(),
        $Findings = @(),
        [AllowEmptyString()][string]$Raw = '',
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Source,
        [int]$DurationMs = 0
    )
    $note = $null
    if ($null -ne $Score -and [string]$Score -ne '') {
        $note = [int]$Score
        if ($note -lt 0) { $note = 0 }
        if ($note -gt 100) { $note = 100 }
    }
    $recs = New-Object System.Collections.Generic.List[string]
    foreach ($rec in @($Recommendations)) {
        if ($null -eq $rec) { continue }
        $texte = ([string]$rec).Trim()
        if ($texte) { [void]$recs.Add($texte) }
    }
    $mets = New-Object System.Collections.Generic.List[object]
    foreach ($met in @($Metrics)) {
        if ($null -ne $met) { [void]$mets.Add($met) }
    }
    $tabs = New-Object System.Collections.Generic.List[object]
    foreach ($tab in @($Tables)) {
        if ($null -ne $tab) { [void]$tabs.Add($tab) }
    }
    $faits = New-Object System.Collections.Generic.List[object]
    foreach ($fait in @($Findings)) {
        if ($null -ne $fait) { [void]$faits.Add($fait) }
    }
    $brut = [string]$Raw
    if ($brut.Length -gt 65500) { $brut = $brut.Substring(0, 65500) + "`n[tronqué]" }
    if (-not $brut) { $brut = $null }
    [pscustomobject]@{
        id              = $Id
        title           = $Title
        status          = $Status
        score           = $note
        summary         = $Summary
        recommendations = $recs.ToArray()
        metrics         = $mets.ToArray()
        tables          = $tabs.ToArray()
        findings        = $faits.ToArray()
        raw             = $brut
        source          = $Source
        durationMs      = $DurationMs
    }
}

function ConvertTo-SanteMetrique {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Label,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Value,
        [ValidateSet('ok', 'warning', 'critical', 'info', 'skipped')][string]$Status = 'info'
    )
    [pscustomobject]@{
        label  = $Label
        value  = $Value
        status = $Status
    }
}

function ConvertTo-SanteConstat {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][ValidateSet('ok', 'warning', 'critical', 'info')][string]$Severity,
        [Parameter(Mandatory = $true)][string]$Message,
        [AllowEmptyString()][string]$Evidence = ''
    )
    [pscustomobject]@{
        severity = $Severity
        message  = $Message
        evidence = $Evidence
    }
}

function ConvertTo-SanteTableau {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Title,
        [Parameter(Mandatory = $true)][string[]]$Columns,
        $Rows
    )
    $lignes = New-Object System.Collections.Generic.List[object]
    foreach ($row in @($Rows)) {
        if ($null -eq $row) { continue }
        $cellules = New-Object System.Collections.Generic.List[string]
        foreach ($cell in @($row)) {
            if ($null -eq $cell) { [void]$cellules.Add('') }
            else { [void]$cellules.Add([string]$cell) }
        }
        [void]$lignes.Add($cellules.ToArray())
    }
    [pscustomobject]@{
        title   = $Title
        columns = @($Columns)
        rows    = $lignes.ToArray()
    }
}

function ConvertTo-SanteSectionRatee {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Id,
        [Parameter(Mandatory = $true)][string]$Title,
        [Parameter(Mandatory = $true)][string]$Source,
        [AllowEmptyString()][string]$Message,
        [int]$DurationMs = 0
    )
    $texte = [string]$Message
    if (-not $texte) { $texte = 'Collecte impossible.' }
    if ($texte.Length -gt 400) { $texte = $texte.Substring(0, 400) }
    $rec = @()
    if ($texte -match '(?i)administrateur|Access is denied|accès refusé') {
        $rec = @("Relancer Santé PC dans une session administrateur pour lire cette section.")
    }
    ConvertTo-SanteSection -Id $Id -Title $Title -Status 'skipped' -Score $null -Summary $texte -Recommendations $rec -Source $Source -DurationMs $DurationMs
}

function Invoke-SanteGarde {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Id,
        [Parameter(Mandatory = $true)][string]$Title,
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][scriptblock]$Corps
    )
    $chrono = [Diagnostics.Stopwatch]::StartNew()
    try {
        $section = & $Corps
        $chrono.Stop()
        if ($null -eq $section) { throw 'Section vide.' }
        try { $section.durationMs = [int]$chrono.ElapsedMilliseconds } catch { $null = $_.Exception.Message }
        $section
    }
    catch {
        $chrono.Stop()
        ConvertTo-SanteSectionRatee -Id $Id -Title $Title -Source $Source -Message ([string]$_.Exception.Message) -DurationMs ([int]$chrono.ElapsedMilliseconds)
    }
}

function Get-SantePireStatut {
    [CmdletBinding()]
    param([string[]]$Statuts)
    $vuOk = $false
    $vuInfo = $false
    $pire = $null
    $rangPire = 0
    foreach ($statut in @($Statuts)) {
        if ([string]::IsNullOrWhiteSpace($statut) -or $statut -eq 'skipped') { continue }
        if ($statut -eq 'ok') { $vuOk = $true; continue }
        if ($statut -eq 'info') { $vuInfo = $true; continue }
        $valeur = 0
        if ($statut -eq 'warning') { $valeur = 2 }
        elseif ($statut -eq 'critical') { $valeur = 3 }
        else { continue }
        if ($valeur -gt $rangPire) {
            $rangPire = $valeur
            $pire = $statut
        }
    }
    if ($pire) { return $pire }
    if ($vuOk) { return 'ok' }
    if ($vuInfo) { return 'info' }
    'skipped'
}

function Get-SanteScorePlancher {
    [CmdletBinding()]
    param($Scores)
    $min = $null
    foreach ($score in @($Scores)) {
        if ($null -eq $score -or [string]$score -eq '') { continue }
        $nombre = [int]$score
        if ($null -eq $min -or $nombre -lt $min) { $min = $nombre }
    }
    $min
}

function Get-SanteStatutEspaceDisque {
    [CmdletBinding()]
    param(
        [double]$PourcentLibre,
        [double]$OctetsLibres,
        [bool]$Systeme
    )
    if ($PourcentLibre -lt 5) {
        return [pscustomobject]@{ Status = 'critical'; Score = 15; Recommandation = "Libérer de l'espace : moins de 5 % libres." }
    }
    if ($PourcentLibre -lt 10) {
        return [pscustomobject]@{ Status = 'warning'; Score = 55; Recommandation = "Libérer de l'espace : moins de 10 % libres." }
    }
    if ($Systeme -and $OctetsLibres -lt 20GB) {
        return [pscustomobject]@{ Status = 'warning'; Score = 55; Recommandation = "Libérer de l'espace sur le volume système : moins de 20 Go libres." }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutUsureBatterie {
    [CmdletBinding()]
    param(
        $Usure = $null,
        [bool]$ChargeImpossible = $false,
        $Cycles = $null
    )
    if ($ChargeImpossible) {
        return [pscustomobject]@{ Status = 'critical'; Score = 15; Recommandation = 'La charge de la batterie est illisible : vérifier la batterie ou le chargeur.' }
    }
    $connu = $false
    $status = 'ok'
    $score = 100
    $texte = ''
    if ($null -ne $Usure) {
        $connu = $true
        $valeur = [double]$Usure
        if ($valeur -lt 0) { $valeur = 0 }
        if ($valeur -gt 0.40) {
            $status = 'critical'
            $score = 20
            $texte = 'Remplacer la batterie : usure supérieure à 40 %.'
        }
        elseif ($valeur -gt 0.20) {
            $status = 'warning'
            $score = 55
            $texte = 'Surveiller la batterie : usure supérieure à 20 %.'
        }
    }
    if ($null -ne $Cycles) {
        $connu = $true
        $n = [int]$Cycles
        if ($n -ge 800 -and $status -ne 'critical') {
            $status = 'warning'
            if ($score -gt 50) { $score = 50 }
            if (-not $texte) { $texte = 'La batterie a dépassé 800 cycles : prévoir son remplacement.' }
        }
        elseif ($n -ge 500 -and $status -eq 'ok') {
            $status = 'warning'
            $score = 60
            $texte = 'La batterie dépasse 500 cycles.'
        }
    }
    if (-not $connu) {
        return [pscustomobject]@{ Status = 'skipped'; Score = $null; Recommandation = '' }
    }
    [pscustomobject]@{ Status = $status; Score = $score; Recommandation = $texte }
}

function Get-SanteStatutMemoire {
    [CmdletBinding()]
    param($PourcentUtilise = $null)
    if ($null -eq $PourcentUtilise) {
        return [pscustomobject]@{ Status = 'info'; Score = $null; Recommandation = '' }
    }
    $valeur = [double]$PourcentUtilise
    if ($valeur -ge 95) {
        return [pscustomobject]@{ Status = 'critical'; Score = 25; Recommandation = 'Fermer les applications gourmandes ou ajouter de la mémoire : plus de 95 % utilisés.' }
    }
    if ($valeur -ge 85) {
        return [pscustomobject]@{ Status = 'warning'; Score = 55; Recommandation = 'La mémoire est chargée (plus de 85 %) : fermer les applications inutiles ou ajouter de la RAM.' }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutVitesseMemoire {
    [CmdletBinding()]
    param([bool]$Ecart)
    if ($Ecart) {
        return [pscustomobject]@{ Status = 'warning'; Score = 60; Recommandation = 'Activer le profil mémoire du firmware (XMP, EXPO ou DOCP) : une barrette tourne sous sa vitesse maximale.' }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutCharge {
    [CmdletBinding()]
    param($Charge = $null)
    if ($null -eq $Charge) {
        return [pscustomobject]@{ Status = 'info'; Score = $null; Recommandation = '' }
    }
    $valeur = [double]$Charge
    if ($valeur -ge 98) {
        return [pscustomobject]@{ Status = 'critical'; Score = 20; Recommandation = 'La charge processeur dépasse 98 % au moment de la lecture.' }
    }
    if ($valeur -ge 90) {
        return [pscustomobject]@{ Status = 'warning'; Score = 50; Recommandation = 'La charge processeur dépasse 90 % au moment de la lecture.' }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutSmart {
    [CmdletBinding()]
    param(
        [bool]$Present = $false,
        $Usure = $null,
        $Lectures = $null,
        $Ecritures = $null,
        [bool]$EchecPredit = $false,
        $Temperature = $null
    )
    if (-not $Present) {
        return [pscustomobject]@{ Status = 'skipped'; Score = $null; Recommandation = 'Compteurs SMART non exposés.' }
    }
    $lect = 0
    $ecr = 0
    if ($null -ne $Lectures) { $lect = [int64]$Lectures }
    if ($null -ne $Ecritures) { $ecr = [int64]$Ecritures }
    if ($lect -gt 0 -or $ecr -gt 0 -or $EchecPredit) {
        return [pscustomobject]@{ Status = 'critical'; Score = 10; Recommandation = 'Remplacer le disque : erreurs non corrigées ou échec prédit.' }
    }
    if ($null -ne $Usure -and [double]$Usure -gt 90) {
        return [pscustomobject]@{ Status = 'critical'; Score = 30; Recommandation = 'Remplacer le disque : usure SMART supérieure à 90 %.' }
    }
    if ($null -ne $Temperature -and [double]$Temperature -ge 70) {
        return [pscustomobject]@{ Status = 'critical'; Score = 30; Recommandation = 'Le disque dépasse 70 °C : vérifier la ventilation.' }
    }
    if ($null -ne $Usure -and [double]$Usure -gt 80) {
        return [pscustomobject]@{ Status = 'warning'; Score = 50; Recommandation = 'Surveiller le disque : usure SMART supérieure à 80 %.' }
    }
    if ($null -ne $Temperature -and [double]$Temperature -ge 60) {
        return [pscustomobject]@{ Status = 'warning'; Score = 55; Recommandation = 'Le disque dépasse 60 °C.' }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutTemperature {
    [CmdletBinding()]
    param($Celsius = $null)
    if ($null -eq $Celsius) {
        return [pscustomobject]@{ Status = 'skipped'; Score = $null; Recommandation = "Aucune sonde de température n'est exposée par Windows." }
    }
    $valeur = [double]$Celsius
    if ($valeur -ge 95) {
        return [pscustomobject]@{ Status = 'critical'; Score = 20; Recommandation = 'La zone thermique dépasse 95 °C : arrêter la charge et vérifier le refroidissement.' }
    }
    if ($valeur -ge 85) {
        return [pscustomobject]@{ Status = 'warning'; Score = 50; Recommandation = 'La zone thermique dépasse 85 °C : vérifier la ventilation et la pâte thermique.' }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutLicence {
    [CmdletBinding()]
    param($Code = $null)
    if ($null -eq $Code -or [string]$Code -eq '') {
        return [pscustomobject]@{ Status = 'skipped'; Score = $null; Recommandation = 'Licence Windows illisible.' }
    }
    $valeur = [int]$Code
    if ($valeur -eq 1) {
        return [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
    }
    if ($valeur -eq 2 -or $valeur -eq 5 -or $valeur -eq 6) {
        return [pscustomobject]@{ Status = 'warning'; Score = 50; Recommandation = 'La licence Windows est en période de grâce ou en notification.' }
    }
    if ($valeur -eq 0 -or $valeur -eq 3 -or $valeur -eq 4) {
        return [pscustomobject]@{ Status = 'critical'; Score = 15; Recommandation = "La licence Windows n'est pas valide." }
    }
    [pscustomobject]@{ Status = 'info'; Score = 70; Recommandation = 'État de licence Windows non reconnu.' }
}

function Get-SanteStatutJournal {
    [CmdletBinding()]
    param(
        [int]$Critique = 0,
        [int]$Erreurs = 0,
        [int]$KernelPower41 = 0,
        [int]$DiskFaults = 0,
        [int]$Ntfs55 = 0
    )
    if ($DiskFaults -gt 0) {
        return [pscustomobject]@{ Status = 'critical'; Score = 15; Recommandation = 'Le journal signale des erreurs disque (événements 7, 51 ou 153).' }
    }
    if ($Ntfs55 -gt 3) {
        return [pscustomobject]@{ Status = 'critical'; Score = 25; Recommandation = 'Plusieurs événements NTFS 55 : vérifier le volume.' }
    }
    if ($Critique -gt 3 -or $Erreurs -gt 50 -or $KernelPower41 -ge 2) {
        return [pscustomobject]@{ Status = 'critical'; Score = 25; Recommandation = 'Le journal contient des erreurs critiques ou des arrêts brutaux répétés sur 30 jours.' }
    }
    if ($Critique -ge 1 -or $Erreurs -gt 10 -or $KernelPower41 -eq 1 -or $Ntfs55 -gt 0) {
        return [pscustomobject]@{ Status = 'warning'; Score = 50; Recommandation = 'Des erreurs sont présentes dans les journaux System et Application sur 30 jours.' }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutFiabilite {
    [CmdletBinding()]
    param($Indice = $null)
    if ($null -eq $Indice) {
        return [pscustomobject]@{ Status = 'skipped'; Score = $null; Recommandation = 'Indice de fiabilité absent.' }
    }
    $valeur = [double]$Indice
    if ($valeur -lt 0) { $valeur = 0 }
    if ($valeur -gt 10) { $valeur = 10 }
    $score = [int][math]::Round($valeur * 10)
    if ($valeur -lt 5) {
        return [pscustomobject]@{ Status = 'warning'; Score = $score; Recommandation = "L'indice de fiabilité est inférieur à 5 : examiner les pannes récentes." }
    }
    [pscustomobject]@{ Status = 'ok'; Score = $score; Recommandation = '' }
}

function Get-SanteStatutImage {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Etat)
    if ($Etat -eq 'Healthy') {
        return [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
    }
    if ($Etat -eq 'Repairable') {
        return [pscustomobject]@{ Status = 'critical'; Score = 30; Recommandation = 'Le magasin de composants est réparable : planifier une réparation DISM après sauvegarde. Ce script ne lance pas RestoreHealth.' }
    }
    if ($Etat -eq 'NonRepairable') {
        return [pscustomobject]@{ Status = 'critical'; Score = 10; Recommandation = "Le magasin de composants n'est pas réparable par l'entretien courant." }
    }
    [pscustomobject]@{ Status = 'skipped'; Score = $null; Recommandation = '' }
}

function Get-SanteStatutTrim {
    [CmdletBinding()]
    param($Valeur = $null)
    if ($null -eq $Valeur -or [string]$Valeur -eq '') {
        return [pscustomobject]@{ Status = 'skipped'; Score = $null; Recommandation = 'État TRIM illisible.' }
    }
    $nombre = [int]$Valeur
    if ($nombre -eq 0) {
        return [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
    }
    if ($nombre -eq 1) {
        return [pscustomobject]@{ Status = 'warning'; Score = 40; Recommandation = 'Réactiver TRIM (DisableDeleteNotify = 0) sur le SSD.' }
    }
    [pscustomobject]@{ Status = 'info'; Score = 70; Recommandation = 'Valeur TRIM inattendue.' }
}

function Get-SanteStatutSmb {
    [CmdletBinding()]
    param($Active = $null)
    if ($null -eq $Active) {
        return [pscustomobject]@{ Status = 'skipped'; Score = $null; Recommandation = 'État SMBv1 illisible.' }
    }
    if ([bool]$Active) {
        return [pscustomobject]@{ Status = 'critical'; Score = 10; Recommandation = 'Désactiver SMBv1 : ce protocole est obsolète.' }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutUac {
    [CmdletBinding()]
    param(
        $EnableLua = $null,
        $Consentement = $null
    )
    if ($null -eq $EnableLua) {
        return [pscustomobject]@{ Status = 'skipped'; Score = $null; Recommandation = 'Stratégie UAC illisible.' }
    }
    if (-not [bool][int]$EnableLua) {
        return [pscustomobject]@{ Status = 'critical'; Score = 10; Recommandation = "Réactiver le contrôle de compte utilisateur." }
    }
    if ($null -ne $Consentement -and [int]$Consentement -eq 0) {
        return [pscustomobject]@{ Status = 'warning'; Score = 45; Recommandation = "L'UAC ne demande pas de confirmation à l'administrateur." }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutBitLocker {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Protection)
    if ([string]::IsNullOrWhiteSpace($Protection)) {
        return [pscustomobject]@{ Status = 'skipped'; Score = $null; Recommandation = "État BitLocker illisible. La clé de récupération n'est pas lue." }
    }
    if ($Protection -eq 'On') {
        return [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
    }
    if ($Protection -eq 'Off') {
        return [pscustomobject]@{ Status = 'warning'; Score = 50; Recommandation = 'Activer BitLocker sur le volume système.' }
    }
    [pscustomobject]@{ Status = 'info'; Score = 70; Recommandation = 'Chiffrement BitLocker en cours ou état intermédiaire.' }
}

function Get-SanteStatutDefender {
    [CmdletBinding()]
    param(
        $TempsReel = $null,
        $AgeJours = $null
    )
    if ($null -eq $TempsReel -or $null -eq $AgeJours) {
        return [pscustomobject]@{ Status = 'skipped'; Score = $null; Recommandation = 'État Microsoft Defender illisible.' }
    }
    if (-not [bool]$TempsReel) {
        return [pscustomobject]@{ Status = 'warning'; Score = 45; Recommandation = 'Réactiver la protection en temps réel de Microsoft Defender.' }
    }
    if ([double]$AgeJours -gt 7) {
        return [pscustomobject]@{ Status = 'warning'; Score = 45; Recommandation = 'Mettre à jour les signatures Microsoft Defender (plus de 7 jours).' }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutSecureBoot {
    [CmdletBinding()]
    param($Actif = $null)
    if ($null -eq $Actif) {
        return [pscustomobject]@{ Status = 'skipped'; Score = $null; Recommandation = 'Secure Boot illisible.' }
    }
    if ([bool]$Actif) {
        return [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
    }
    [pscustomobject]@{ Status = 'warning'; Score = 50; Recommandation = 'Activer Secure Boot dans le firmware.' }
}

function Get-SanteStatutDemarrage {
    [CmdletBinding()]
    param($Secondes = $null)
    if ($null -eq $Secondes) {
        return [pscustomobject]@{ Status = 'skipped'; Score = $null; Recommandation = 'Durée de démarrage non enregistrée.' }
    }
    $valeur = [double]$Secondes
    if ($valeur -gt 120) {
        return [pscustomobject]@{ Status = 'critical'; Score = 30; Recommandation = 'Le démarrage dépasse 120 s : réduire les programmes lancés avec la session.' }
    }
    if ($valeur -gt 60) {
        return [pscustomobject]@{ Status = 'warning'; Score = 55; Recommandation = 'Le démarrage dépasse 60 s.' }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutProgrammeDemarrage {
    [CmdletBinding()]
    param([int]$Nombre = 0)
    if ($Nombre -gt 25) {
        return [pscustomobject]@{ Status = 'critical'; Score = 35; Recommandation = 'Plus de 25 programmes se lancent avec la session.' }
    }
    if ($Nombre -gt 15) {
        return [pscustomobject]@{ Status = 'warning'; Score = 55; Recommandation = 'Plus de 15 programmes se lancent avec la session.' }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutTestMemoire {
    [CmdletBinding()]
    param(
        [ValidateSet('aucun', 'ok', 'erreurs')][string]$Resultat = 'aucun',
        [bool]$WheaNonCorrige = $false,
        [bool]$WheaCorrige = $false,
        [bool]$BugcheckMemoire = $false
    )
    if ($Resultat -eq 'erreurs') {
        return [pscustomobject]@{ Status = 'critical'; Score = 10; Recommandation = 'Le diagnostic mémoire Windows a détecté des erreurs : remplacer la barrette incriminée.' }
    }
    if ($BugcheckMemoire) {
        return [pscustomobject]@{ Status = 'critical'; Score = 15; Recommandation = 'Un écran bleu lié à la mémoire est enregistré : tester la RAM puis remplacer la barrette fautive.' }
    }
    if ($WheaNonCorrige) {
        return [pscustomobject]@{ Status = 'critical'; Score = 15; Recommandation = 'Une erreur matérielle WHEA non corrigée est enregistrée.' }
    }
    if ($WheaCorrige) {
        return [pscustomobject]@{ Status = 'warning'; Score = 50; Recommandation = 'Des erreurs matérielles corrigées (WHEA) sont enregistrées : surveiller la RAM.' }
    }
    if ($Resultat -eq 'ok') {
        return [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
    }
    [pscustomobject]@{ Status = 'info'; Score = $null; Recommandation = "Aucun diagnostic mémoire Windows n'est enregistré. Relancer avec -ScheduleMemoryTest pour le programmer au prochain démarrage." }
}

function Get-SanteStatutMaj {
    [CmdletBinding()]
    param(
        $AgeJours = $null,
        [bool]$Redemarrage = $false,
        [bool]$ServiceArrete = $false
    )
    if ($null -ne $AgeJours -and [double]$AgeJours -gt 90) {
        return [pscustomobject]@{ Status = 'critical'; Score = 30; Recommandation = 'Installer les mises à jour Windows : la dernière mise à jour connue a plus de 90 jours.' }
    }
    if ($Redemarrage) {
        return [pscustomobject]@{ Status = 'warning'; Score = 50; Recommandation = "Redémarrer pour terminer l'installation des mises à jour." }
    }
    if ($ServiceArrete) {
        return [pscustomobject]@{ Status = 'warning'; Score = 50; Recommandation = 'Démarrer le service Windows Update (wuauserv).' }
    }
    if ($null -ne $AgeJours -and [double]$AgeJours -gt 45) {
        return [pscustomobject]@{ Status = 'warning'; Score = 50; Recommandation = 'Rechercher les mises à jour : la dernière a plus de 45 jours.' }
    }
    if ($null -eq $AgeJours) {
        return [pscustomobject]@{ Status = 'info'; Score = $null; Recommandation = 'Date de dernière mise à jour illisible.' }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutReseau {
    [CmdletBinding()]
    param(
        [bool]$LienActif = $false,
        $Internet = $null,
        $Dns = $null,
        [int]$Erreurs = 0
    )
    if ($Erreurs -gt 100) {
        return [pscustomobject]@{ Status = 'critical'; Score = 30; Recommandation = 'La carte réseau cumule plus de 100 erreurs : vérifier le câble, le pilote ou le point d accès.' }
    }
    if (-not $LienActif) {
        return [pscustomobject]@{ Status = 'warning'; Score = 40; Recommandation = "Aucune interface réseau n'est connectée." }
    }
    if ($null -ne $Internet -and -not [bool]$Internet) {
        return [pscustomobject]@{ Status = 'warning'; Score = 55; Recommandation = 'La connexion vers Internet (TCP 443) a échoué.' }
    }
    if ($null -ne $Dns -and -not [bool]$Dns) {
        return [pscustomobject]@{ Status = 'warning'; Score = 55; Recommandation = 'La résolution DNS a échoué.' }
    }
    if ($Erreurs -gt 0) {
        return [pscustomobject]@{ Status = 'warning'; Score = 60; Recommandation = 'Des erreurs sont comptées sur la carte réseau.' }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutPareFeu {
    [CmdletBinding()]
    param(
        [int]$Profils = 0,
        [int]$Desactives = 0
    )
    if ($Profils -le 0) {
        return [pscustomobject]@{ Status = 'skipped'; Score = $null; Recommandation = 'Profils de pare-feu illisibles.' }
    }
    if ($Desactives -ge $Profils) {
        return [pscustomobject]@{ Status = 'critical'; Score = 20; Recommandation = 'Tous les profils du pare-feu Windows sont désactivés.' }
    }
    if ($Desactives -gt 0) {
        return [pscustomobject]@{ Status = 'warning'; Score = 50; Recommandation = 'Un profil du pare-feu Windows est désactivé.' }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutTpm {
    [CmdletBinding()]
    param(
        $Present = $null,
        $Pret = $null
    )
    if ($null -eq $Present) {
        return [pscustomobject]@{ Status = 'skipped'; Score = $null; Recommandation = 'TPM illisible.' }
    }
    if (-not [bool]$Present) {
        return [pscustomobject]@{ Status = 'warning'; Score = 40; Recommandation = "Aucun TPM n'est exposé." }
    }
    if ($null -eq $Pret -or -not [bool]$Pret) {
        return [pscustomobject]@{ Status = 'warning'; Score = 45; Recommandation = "Le module TPM est présent mais pas prêt." }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutPiloteAge {
    [CmdletBinding()]
    param($AgeJours = $null)
    if ($null -eq $AgeJours) {
        return [pscustomobject]@{ Status = 'info'; Score = $null; Recommandation = 'Date du pilote graphique inconnue.' }
    }
    if ([double]$AgeJours -gt 540) {
        return [pscustomobject]@{ Status = 'warning'; Score = 50; Recommandation = 'Le pilote graphique a plus de 18 mois : installer la version du fabricant.' }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutServiceArrete {
    [CmdletBinding()]
    param([int]$Nombre = 0)
    if ($Nombre -le 0) {
        return [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
    }
    if ($Nombre -gt 5) {
        return [pscustomobject]@{ Status = 'warning'; Score = 40; Recommandation = 'Plusieurs services en démarrage Automatique sont arrêtés.' }
    }
    [pscustomobject]@{ Status = 'warning'; Score = 60; Recommandation = 'Des services en démarrage Automatique sont arrêtés.' }
}

function Get-SanteStatutFirmwareAge {
    [CmdletBinding()]
    param($AgeJours = $null)
    if ($null -eq $AgeJours) {
        return [pscustomobject]@{ Status = 'info'; Score = $null; Recommandation = 'Date du firmware illisible.' }
    }
    if ([double]$AgeJours -gt 1825) {
        return [pscustomobject]@{ Status = 'warning'; Score = 50; Recommandation = 'Le firmware a plus de 5 ans : vérifier une mise à jour chez le fabricant.' }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteStatutPerformance {
    [CmdletBinding()]
    param(
        $Charge = $null,
        $Disque = $null,
        $DisponibleMo = $null,
        $TotalMo = $null
    )
    if ($null -eq $Charge -and $null -eq $Disque -and $null -eq $DisponibleMo) {
        return [pscustomobject]@{ Status = 'skipped'; Score = $null; Recommandation = 'Compteurs de performance illisibles.' }
    }
    $pourcentLibre = $null
    if ($null -ne $DisponibleMo -and $null -ne $TotalMo -and [double]$TotalMo -gt 0) {
        $pourcentLibre = 100.0 * [double]$DisponibleMo / [double]$TotalMo
    }
    $texte = ''
    $niveau = 'ok'
    if ($null -ne $Charge -and [double]$Charge -ge 98) { $niveau = 'critical'; $texte = 'La charge processeur dépasse 98 %.' }
    elseif ($null -ne $Disque -and [double]$Disque -ge 95) { $niveau = 'critical'; $texte = "Le disque est saturé (plus de 95 % de temps d'activité)." }
    elseif ($null -ne $DisponibleMo -and [double]$DisponibleMo -lt 500) { $niveau = 'critical'; $texte = 'Moins de 500 Mo de mémoire sont disponibles.' }
    elseif ($null -ne $pourcentLibre -and $pourcentLibre -lt 5) { $niveau = 'critical'; $texte = 'Moins de 5 % de la mémoire est disponible.' }
    elseif ($null -ne $Charge -and [double]$Charge -ge 90) { $niveau = 'warning'; $texte = 'La charge processeur dépasse 90 %.' }
    elseif ($null -ne $Disque -and [double]$Disque -ge 80) { $niveau = 'warning'; $texte = "Le disque dépasse 80 % de temps d'activité." }
    elseif ($null -ne $DisponibleMo -and [double]$DisponibleMo -lt 1024) { $niveau = 'warning'; $texte = 'Moins de 1 Go de mémoire est disponible.' }
    elseif ($null -ne $pourcentLibre -and $pourcentLibre -lt 10) { $niveau = 'warning'; $texte = 'Moins de 10 % de la mémoire est disponible.' }
    if ($niveau -eq 'critical') {
        return [pscustomobject]@{ Status = 'critical'; Score = 25; Recommandation = $texte }
    }
    if ($niveau -eq 'warning') {
        return [pscustomobject]@{ Status = 'warning'; Score = 55; Recommandation = $texte }
    }
    [pscustomobject]@{ Status = 'ok'; Score = 100; Recommandation = '' }
}

function Get-SanteVerdictDism {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Texte)
    if ([string]::IsNullOrWhiteSpace($Texte)) { return '' }
    if ($Texte -match 'NonRepairable|not repairable|pas réparable|pas reparable') { return 'NonRepairable' }
    if ($Texte -match 'Repairable|is repairable|est réparable|est reparable') { return 'Repairable' }
    if ($Texte -match 'Healthy|No component store corruption|Aucune alt') { return 'Healthy' }
    ''
}

function ConvertFrom-SanteEnergie {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Texte)
    $erreurs = 0
    $avert = 0
    if ($Texte -match '(?i)(\d+)\s+Errors?') { $erreurs = [int]$Matches[1] }
    elseif ($Texte -match '(?i)(\d+)\s+Erreurs?') { $erreurs = [int]$Matches[1] }
    if ($Texte -match '(?i)(\d+)\s+Warnings?') { $avert = [int]$Matches[1] }
    elseif ($Texte -match '(?i)(\d+)\s+Avertissements?') { $avert = [int]$Matches[1] }
    [pscustomobject]@{
        Erreurs         = $erreurs
        Avertissements  = $avert
    }
}

function ConvertFrom-SanteWifi {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Texte)
    $ssid = ''
    $signal = $null
    $etat = ''
    $debit = ''
    $radio = ''
    foreach ($ligne in @([string]$Texte -split '\r?\n')) {
        if ($ligne -match '(?i)^\s*SSID\s*:\s*(.+)$') { $ssid = $Matches[1].Trim() }
        elseif ($ligne -match '(?i)Signal\s*:\s*(\d+)') { $signal = [int]$Matches[1] }
        elseif ($ligne -match '(?i)^\s*(?:State|État|Etat)\s*:\s*(.+)$') { $etat = $Matches[1].Trim() }
        elseif ($ligne -match '(?i)Receive rate \(Mbps\)\s*:\s*(\d+)') { $debit = $Matches[1] }
        elseif ($ligne -match '(?i)Radio type\s*:\s*(.+)$') { $radio = $Matches[1].Trim() }
    }
    [pscustomobject]@{
        Ssid    = $ssid
        Signal  = $signal
        Etat    = $etat
        Debit   = $debit
        Radio   = $radio
        Present = [bool]($Texte -match '(?i)SSID|Wi-Fi|Wireless')
    }
}

function ConvertFrom-SanteTrim {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Texte)
    $ntfs = $null
    $refs = $null
    foreach ($trouve in @([regex]::Matches([string]$Texte, '(?i)(NTFS|ReFS)\s+DisableDeleteNotify\s*=\s*(\d+)'))) {
        $nom = [string]$trouve.Groups[1].Value
        $nombre = [int]$trouve.Groups[2].Value
        if ($nom -match '(?i)NTFS') { $ntfs = $nombre }
        else { $refs = $nombre }
    }
    [pscustomobject]@{
        Ntfs = $ntfs
        Refs = $refs
    }
}

function ConvertFrom-SanteBatterieXml {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Texte)
    $liste = New-Object System.Collections.Generic.List[object]
    if ([string]::IsNullOrWhiteSpace($Texte)) { return $liste.ToArray() }
    $propre = [string]$Texte -replace 'xmlns="[^"]*"', ''
    $xml = $null
    try { $xml = [xml]$propre } catch { return $liste.ToArray() }
    foreach ($noeud in @($xml.GetElementsByTagName('Battery'))) {
        if ($null -eq $noeud) { continue }
        $design = $null
        $plein = $null
        $cycles = $null
        if ($noeud.DesignCapacity) { $design = [string]$noeud.DesignCapacity }
        if ($noeud.FullChargeCapacity) { $plein = [string]$noeud.FullChargeCapacity }
        if ($noeud.CycleCount) { $cycles = [string]$noeud.CycleCount }
        if (-not $design -and -not $plein) { continue }
        [void]$liste.Add([pscustomobject]@{
                Chemistry = [string]$noeud.Chemistry
                Design    = $design
                Full      = $plein
                Cycles    = $cycles
            })
    }
    $liste.ToArray()
}

function ConvertTo-SanteTypeMemoire {
    [CmdletBinding()]
    param($Code = $null)
    if ($null -eq $Code -or [string]$Code -eq '') { return '' }
    switch ([int]$Code) {
        20 { return 'DDR' }
        21 { return 'DDR2' }
        24 { return 'DDR3' }
        26 { return 'DDR4' }
        30 { return 'LPDDR4' }
        34 { return 'DDR5' }
        35 { return 'LPDDR5' }
        default { return '' }
    }
}

function ConvertTo-SanteFormatMemoire {
    [CmdletBinding()]
    param($Code = $null)
    if ($null -eq $Code -or [string]$Code -eq '') { return '' }
    switch ([int]$Code) {
        8 { return 'DIMM' }
        12 { return 'SODIMM' }
        default { return '' }
    }
}

function Format-SanteGo {
    [CmdletBinding()]
    param($Octets = $null)
    if ($null -eq $Octets) { return 'n/d' }
    (Format-SanteNombre -Nombre ([double]$Octets / 1GB)) + ' Go'
}

function Get-SanteTexteCourt {
    [CmdletBinding()]
    param(
        [AllowEmptyString()][string]$Texte,
        [int]$Max = 240
    )
    $propre = ([string]$Texte -replace '\s+', ' ').Trim()
    if ($propre.Length -gt $Max) { return $propre.Substring(0, $Max) + '…' }
    $propre
}

function Get-SanteExecutable {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Nom)
    if ($env:SystemRoot) {
        $candidat = Join-Path $env:SystemRoot ('System32\' + $Nom)
        if (Test-Path -LiteralPath $candidat -ErrorAction SilentlyContinue) { return $candidat }
    }
    $Nom
}

function Get-SanteEvenementBrut {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Journal,
        [string]$Fournisseur = '',
        [int[]]$Identifiant = @(),
        [int[]]$Niveau = @(),
        [int]$Jours = 30,
        [int]$Max = 40,
        [int]$Millisecondes = 0
    )
    $delai = Get-SanteDelai -Valeur $Millisecondes
    $action = {
        param($JournalInterne, $FournisseurInterne, $Ids, $Niveaux, $JoursInterne, $MaxInterne)
        $filtre = @{
            LogName   = [string]$JournalInterne
            StartTime = (Get-Date).AddDays(0 - [int]$JoursInterne)
        }
        if ($FournisseurInterne) { $filtre['ProviderName'] = [string]$FournisseurInterne }
        $idListe = @($Ids | Where-Object { $null -ne $_ })
        if ($idListe.Count -gt 0) { $filtre['Id'] = $idListe }
        $nivListe = @($Niveaux | Where-Object { $null -ne $_ })
        if ($nivListe.Count -gt 0) { $filtre['Level'] = $nivListe }
        $brut = @()
        try {
            $brut = @(Get-WinEvent -FilterHashtable $filtre -MaxEvents ([int]$MaxInterne) -ErrorAction Stop)
        }
        catch {
            $msg = [string]$_.Exception.Message + ' ' + [string]$_.FullyQualifiedErrorId
            if ($msg -match 'No events were found|Aucun événement|NoMatchingEventsFound') {
                return [pscustomobject]@{ Elements = @(); Erreur = '' }
            }
            return [pscustomobject]@{ Elements = @(); Erreur = [string]$_.Exception.Message }
        }
        $sortie = New-Object System.Collections.Generic.List[object]
        $seuil = (Get-Date).AddDays(0 - [int]$JoursInterne)
        foreach ($evenement in @($brut)) {
            if ($null -eq $evenement) { continue }
            if ($null -ne $evenement.TimeCreated) {
                try {
                    if ([datetime]$evenement.TimeCreated -lt $seuil) { continue }
                }
                catch { $null = $_.Exception.Message }
            }
            $message = [string]$evenement.Message
            if ($message.Length -gt 300) { $message = $message.Substring(0, 300) }
            $id = 0
            $niveauEvt = 0
            try { $id = [int]$evenement.Id } catch { $id = 0 }
            try { $niveauEvt = [int]$evenement.Level } catch { $niveauEvt = 0 }
            [void]$sortie.Add([pscustomobject]@{
                    Id       = $id
                    Level    = $niveauEvt
                    Provider = [string]$evenement.ProviderName
                    Message  = $message
                    Log      = [string]$evenement.LogName
                })
        }
        [pscustomobject]@{ Elements = $sortie.ToArray(); Erreur = '' }
    }
    $data = Invoke-SanteBorne -Action $action -Millisecondes $delai -Argument @($Journal, $Fournisseur, $Identifiant, $Niveau, $Jours, $Max)
    if ($null -eq $data) { return @() }
    if ($data.Erreur) { throw [string]$data.Erreur }
    @($data.Elements | Where-Object { $null -ne $_ })
}

function ConvertTo-SanteJsonTexte {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Texte)
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $Texte.ToCharArray()) {
        $code = [int][char]$ch
        if ($code -eq 8) { [void]$sb.Append('\b') }
        elseif ($code -eq 9) { [void]$sb.Append('\t') }
        elseif ($code -eq 10) { [void]$sb.Append('\n') }
        elseif ($code -eq 12) { [void]$sb.Append('\f') }
        elseif ($code -eq 13) { [void]$sb.Append('\r') }
        elseif ($code -eq 34) { [void]$sb.Append('\"') }
        elseif ($code -eq 92) { [void]$sb.Append('\\') }
        elseif ($code -lt 32) { [void]$sb.Append(('\u{0:x4}' -f $code)) }
        else { [void]$sb.Append($ch) }
    }
    $sb.ToString()
}

function ConvertTo-SanteJson {
    [CmdletBinding()]
    param($Valeur)
    if ($null -eq $Valeur) { return 'null' }
    if ($Valeur -is [bool]) {
        if ($Valeur) { return 'true' }
        return 'false'
    }
    if ($Valeur -is [string]) { return '"' + (ConvertTo-SanteJsonTexte -Texte $Valeur) + '"' }
    if ($Valeur -is [datetime] -or $Valeur -is [datetimeoffset]) {
        return '"' + (ConvertTo-SanteJsonTexte -Texte ([string]$Valeur)) + '"'
    }
    $numerique = $Valeur -is [byte] -or $Valeur -is [int16] -or $Valeur -is [int32] -or $Valeur -is [int64] -or $Valeur -is [uint16] -or $Valeur -is [uint32] -or $Valeur -is [uint64] -or $Valeur -is [decimal] -or $Valeur -is [single] -or $Valeur -is [double]
    if ($numerique) {
        return [string]::Format([Globalization.CultureInfo]::InvariantCulture, '{0}', $Valeur)
    }
    if ($Valeur -is [System.Collections.IList]) {
        $parts = New-Object System.Collections.Generic.List[string]
        foreach ($item in $Valeur) {
            [void]$parts.Add((ConvertTo-SanteJson -Valeur $item))
        }
        return '[' + ($parts -join ',') + ']'
    }
    $props = @($Valeur.PSObject.Properties | Where-Object { $_.MemberType -eq 'NoteProperty' -or $_.MemberType -eq 'Property' })
    if ($props.Count -eq 0) {
        return '"' + (ConvertTo-SanteJsonTexte -Texte ([string]$Valeur)) + '"'
    }
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($prop in $props) {
        $cle = '"' + (ConvertTo-SanteJsonTexte -Texte ([string]$prop.Name)) + '"'
        $val = ConvertTo-SanteJson -Valeur $prop.Value
        [void]$parts.Add($cle + ':' + $val)
    }
    '{' + ($parts -join ',') + '}'
}

function Protect-SanteValeur {
    [CmdletBinding()]
    param($Valeur, [int]$Profondeur = 0)
    if ($Profondeur -gt 8 -or $null -eq $Valeur) { return $Valeur }
    if ($Valeur -is [string]) { return (Protect-SanteMessage -Message $Valeur) }
    $numerique = $Valeur -is [bool] -or $Valeur -is [byte] -or $Valeur -is [int16] -or $Valeur -is [int32] -or $Valeur -is [int64] -or $Valeur -is [uint16] -or $Valeur -is [uint32] -or $Valeur -is [uint64] -or $Valeur -is [decimal] -or $Valeur -is [single] -or $Valeur -is [double]
    if ($numerique) { return $Valeur }
    if ($Valeur -is [System.Collections.IList]) {
        $liste = New-Object System.Collections.Generic.List[object]
        foreach ($item in $Valeur) {
            [void]$liste.Add((Protect-SanteValeur -Valeur $item -Profondeur ($Profondeur + 1)))
        }
        return $liste.ToArray()
    }
    foreach ($prop in @($Valeur.PSObject.Properties)) {
        if ($prop.MemberType -ne 'NoteProperty') { continue }
        $prop.Value = Protect-SanteValeur -Valeur $prop.Value -Profondeur ($Profondeur + 1)
    }
    $Valeur
}

function Protect-SanteTailleJson {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Corps,
        [int]$MaxOctets = 245000
    )
    $json = ConvertTo-SanteJson -Valeur $Corps
    if ([Text.Encoding]::UTF8.GetByteCount($json) -le $MaxOctets) { return $json }
    foreach ($section in @($Corps.sections)) {
        if ($null -eq $section) { continue }
        try { $section.raw = $null } catch { $null = $_.Exception.Message }
    }
    $json = ConvertTo-SanteJson -Valeur $Corps
    if ([Text.Encoding]::UTF8.GetByteCount($json) -le $MaxOctets) { return $json }
    foreach ($section in @($Corps.sections)) {
        if ($null -eq $section -or [string]$section.id -ne 'software') { continue }
        foreach ($table in @($section.tables)) {
            if ($null -eq $table) { continue }
            $lignes = @($table.rows)
            if ($lignes.Count -gt 40) { $table.rows = @($lignes | Select-Object -First 40) }
        }
    }
    ConvertTo-SanteJson -Valeur $Corps
}

function Get-SanteListeTexte {
    [CmdletBinding()]
    param([string[]]$Valeurs)
    $vus = @{}
    $liste = New-Object System.Collections.Generic.List[string]
    foreach ($valeur in @($Valeurs)) {
        if ($null -eq $valeur) { continue }
        $texte = ([string]$valeur).Trim()
        if (-not $texte) { continue }
        if ($vus.ContainsKey($texte)) { continue }
        $vus[$texte] = $true
        [void]$liste.Add($texte)
    }
    $liste.ToArray()
}

function ConvertTo-SanteConstatSeuil {
    [CmdletBinding()]
    param($Verdict, [string]$Evidence)
    if ($null -eq $Verdict) { return $null }
    $texte = [string]$Verdict.Recommandation
    if (-not $texte) { return $null }
    $sev = [string]$Verdict.Status
    if ($sev -ne 'warning' -and $sev -ne 'critical' -and $sev -ne 'info') { return $null }
    ConvertTo-SanteConstat -Severity $sev -Message $texte -Evidence $Evidence
}

function Get-SanteSectionSysteme {
    [CmdletBinding()]
    param()
    $source = 'Get-CimInstance Win32_OperatingSystem, Get-CimInstance SoftwareLicensingProduct, Get-ComputerInfo'
    Invoke-SanteGarde -Id 'system' -Title 'Système' -Source $source -Corps {
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai -Valeur 25000) -Action {
            $osNom = ''
            $version = ''
            $build = ''
            $arch = ''
            $uptime = ''
            $install = ''
            $licenceCode = $null
            $licenceNom = ''
            $modele = ''
            $erreur = ''
            try {
                $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
                foreach ($item in @($os)) {
                    if ($null -eq $item) { continue }
                    if ($item.Caption) { $osNom = [string]$item.Caption }
                    if ($item.Version) { $version = [string]$item.Version }
                    if ($item.BuildNumber) { $build = [string]$item.BuildNumber }
                    if ($item.OSArchitecture) { $arch = [string]$item.OSArchitecture }
                    if ($item.LastBootUpTime) {
                        $span = (Get-Date) - [datetime]$item.LastBootUpTime
                        $uptime = ([string][int][math]::Floor($span.TotalDays)) + ' j ' + [string]$span.Hours + ' h'
                    }
                    if ($item.InstallDate) {
                        try { $install = ([datetime]$item.InstallDate).ToString('yyyy-MM-dd') } catch { $install = '' }
                    }
                }
            }
            catch { $erreur = [string]$_.Exception.Message }
            try {
                $produits = @(Get-CimInstance -ClassName SoftwareLicensingProduct -ErrorAction Stop)
                foreach ($produit in $produits) {
                    if ($null -eq $produit) { continue }
                    $nom = [string]$produit.Name
                    if ($nom -notlike 'Windows*') { continue }
                    if (-not $produit.PartialProductKey) { continue }
                    $licenceNom = $nom
                    if ($null -ne $produit.LicenseStatus) { $licenceCode = [int]$produit.LicenseStatus }
                    break
                }
            }
            catch {
                if (-not $erreur) { $erreur = [string]$_.Exception.Message }
            }
            try {
                $info = Get-ComputerInfo -ErrorAction Stop
                if ($info) {
                    if (-not $osNom -and $info.OsName) { $osNom = [string]$info.OsName }
                    if (-not $version -and $info.OsVersion) { $version = [string]$info.OsVersion }
                    if (-not $build -and $info.OsBuildNumber) { $build = [string]$info.OsBuildNumber }
                    if (-not $arch -and $info.OsArchitecture) { $arch = [string]$info.OsArchitecture }
                    if (-not $uptime -and $info.OsUptime) {
                        $span = [timespan]$info.OsUptime
                        $uptime = ([string][int][math]::Floor($span.TotalDays)) + ' j ' + [string]$span.Hours + ' h'
                    }
                    if ($info.CsModel) { $modele = [string]$info.CsModel }
                }
            }
            catch {
                if (-not $erreur) { $erreur = [string]$_.Exception.Message }
            }
            [pscustomobject]@{
                Nom      = $osNom
                Version  = $version
                Build    = $build
                Arch     = $arch
                Uptime   = $uptime
                Install  = $install
                Licence  = $licenceCode
                LicenceNom = $licenceNom
                Modele   = $modele
                Erreur   = $erreur
            }
        }
        if ($null -eq $data -or (-not $data.Nom -and -not $data.Modele -and $null -eq $data.Licence)) {
            $message = 'Système illisible.'
            if ($data -and $data.Erreur) { $message = [string]$data.Erreur }
            return (ConvertTo-SanteSectionRatee -Id 'system' -Title 'Système' -Source $source -Message $message)
        }
        $licence = Get-SanteStatutLicence -Code $data.Licence
        if ($licence.Status -eq 'skipped' -and $data.Nom) {
            $licence = [pscustomobject]@{ Status = 'info'; Score = $null; Recommandation = [string]$licence.Recommandation }
        }
        $admin = $false
        try { $admin = [bool](Test-SanteAdministrator) } catch { $admin = $false }
        $libelleLicence = 'inconnue'
        switch ([string]$data.Licence) {
            '1' { $libelleLicence = 'sous licence' }
            '0' { $libelleLicence = 'sans licence' }
            '2' { $libelleLicence = 'grâce hors boîte' }
            '3' { $libelleLicence = 'grâce hors tolérance' }
            '4' { $libelleLicence = 'non authentique' }
            '5' { $libelleLicence = 'notification' }
            '6' { $libelleLicence = 'grâce étendue' }
        }
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'Système' -Value ([string]$data.Nom) -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Version' -Value (([string]$data.Version) + ' build ' + [string]$data.Build) -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Architecture' -Value ([string]$data.Arch) -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Uptime' -Value ([string]$data.Uptime) -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Licence' -Value $libelleLicence -Status $licence.Status),
            (ConvertTo-SanteMetrique -Label 'Session élevée' -Value $(if ($admin) { 'oui' } else { 'non' }) -Status $(if ($admin) { 'ok' } else { 'info' }))
        )
        $resume = ([string]$data.Nom + ', ' + $libelleLicence + ', uptime ' + [string]$data.Uptime + '.').Trim()
        $recs = @()
        if ($licence.Recommandation) { $recs = @([string]$licence.Recommandation) }
        if (-not $admin) { $recs += "Session non élevée : certaines lectures matérielles seront ignorées." }
        $faits = @()
        $constat = ConvertTo-SanteConstatSeuil -Verdict $licence -Evidence 'SoftwareLicensingProduct.LicenseStatus'
        if ($constat) { $faits = @($constat) }
        ConvertTo-SanteSection -Id 'system' -Title 'Système' -Status $licence.Status -Score $licence.Score -Summary $resume -Recommendations $recs -Metrics $metrics -Findings $faits -Source $source
    }
}

function Get-SanteSectionProcesseur {
    [CmdletBinding()]
    param()
    $source = 'Get-CimInstance Win32_Processor'
    Invoke-SanteGarde -Id 'cpu' -Title 'Processeur' -Source $source -Corps {
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai) -Action {
            $liste = New-Object System.Collections.Generic.List[object]
            foreach ($p in @(Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop)) {
                if ($null -eq $p) { continue }
                $charge = $null
                $coeurs = $null
                $logiques = $null
                $max = $null
                $courant = $null
                $virt = $null
                if ($null -ne $p.LoadPercentage) { $charge = [int]$p.LoadPercentage }
                if ($null -ne $p.NumberOfCores) { $coeurs = [int]$p.NumberOfCores }
                if ($null -ne $p.NumberOfLogicalProcessors) { $logiques = [int]$p.NumberOfLogicalProcessors }
                if ($null -ne $p.MaxClockSpeed) { $max = [int]$p.MaxClockSpeed }
                if ($null -ne $p.CurrentClockSpeed) { $courant = [int]$p.CurrentClockSpeed }
                if ($null -ne $p.VirtualizationFirmwareEnabled) { $virt = [bool]$p.VirtualizationFirmwareEnabled }
                [void]$liste.Add([pscustomobject]@{
                        Name     = [string]$p.Name
                        Cores    = $coeurs
                        Logical  = $logiques
                        MaxMhz   = $max
                        Current  = $courant
                        Load     = $charge
                        Virtual  = $virt
                    })
            }
            [pscustomobject]@{ Items = $liste.ToArray() }
        }
        $items = @()
        if ($data) { $items = @($data.Items | Where-Object { $null -ne $_ }) }
        if ($items.Count -eq 0) {
            return (ConvertTo-SanteSectionRatee -Id 'cpu' -Title 'Processeur' -Source $source -Message 'Processeur illisible.')
        }
        $premier = $items[0]
        $charge = Get-SanteStatutCharge -Charge $premier.Load
        $status = $charge.Status
        if ($status -eq 'info' -and $premier.Name) { $status = 'ok' }
        $recs = @()
        if ($charge.Recommandation) { $recs += [string]$charge.Recommandation }
        if ($null -ne $premier.Virtual -and -not [bool]$premier.Virtual) {
            $recs += 'La virtualisation est désactivée dans le firmware.'
        }
        $chargeTxt = 'non lue'
        if ($null -ne $premier.Load) { $chargeTxt = [string]$premier.Load + ' %' }
        $freq = 'n/d'
        if ($null -ne $premier.Current -and $null -ne $premier.MaxMhz) { $freq = [string]$premier.Current + ' / ' + [string]$premier.MaxMhz + ' MHz' }
        elseif ($null -ne $premier.MaxMhz) { $freq = [string]$premier.MaxMhz + ' MHz' }
        $virtTxt = 'non exposée'
        $virtStatut = 'info'
        if ($null -ne $premier.Virtual) {
            if ([bool]$premier.Virtual) { $virtTxt = 'activée'; $virtStatut = 'ok' }
            else { $virtTxt = 'désactivée'; $virtStatut = 'info' }
        }
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'Modèle' -Value ([string]$premier.Name) -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Cœurs' -Value (([string]$premier.Cores) + ' / ' + [string]$premier.Logical + ' threads') -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Fréquence' -Value $freq -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Charge' -Value $chargeTxt -Status $charge.Status),
            (ConvertTo-SanteMetrique -Label 'Virtualisation' -Value $virtTxt -Status $virtStatut)
        )
        $resume = ([string]$premier.Name + ', charge ' + $chargeTxt + '.').Trim()
        $faits = @()
        $constat = ConvertTo-SanteConstatSeuil -Verdict $charge -Evidence 'Win32_Processor.LoadPercentage'
        if ($constat) { $faits = @($constat) }
        ConvertTo-SanteSection -Id 'cpu' -Title 'Processeur' -Status $status -Score $charge.Score -Summary $resume -Recommendations $recs -Metrics $metrics -Findings $faits -Source $source
    }
}

function Get-SanteSectionMemoire {
    [CmdletBinding()]
    param()
    $source = 'Get-CimInstance Win32_PhysicalMemory, Win32_PhysicalMemoryArray, Win32_OperatingSystem, Win32_PageFileUsage'
    Invoke-SanteGarde -Id 'ram' -Title 'Mémoire vive' -Source $source -Corps {
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai) -Action {
            $barrettes = New-Object System.Collections.Generic.List[object]
            $slots = $null
            $maxKo = $null
            $totalKo = $null
            $libreKo = $null
            $pages = New-Object System.Collections.Generic.List[object]
            try {
                foreach ($b in @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop)) {
                    if ($null -eq $b) { continue }
                    $slot = [string]$b.DeviceLocator
                    if (-not $slot) { $slot = [string]$b.BankLabel }
                    $taille = $null
                    $vitesse = $null
                    $configuree = $null
                    $typeCode = $null
                    $forme = $null
                    if ($null -ne $b.Capacity) { $taille = [int64]$b.Capacity }
                    if ($null -ne $b.Speed) { $vitesse = [int]$b.Speed }
                    if ($null -ne $b.ConfiguredClockSpeed) { $configuree = [int]$b.ConfiguredClockSpeed }
                    if ($null -ne $b.SMBIOSMemoryType) { $typeCode = [int]$b.SMBIOSMemoryType }
                    if ($null -ne $b.FormFactor) { $forme = [int]$b.FormFactor }
                    [void]$barrettes.Add([pscustomobject]@{
                            Slot       = $slot
                            Taille     = $taille
                            Vitesse    = $vitesse
                            Configuree = $configuree
                            Fabricant  = [string]$b.Manufacturer
                            Reference  = ([string]$b.PartNumber).Trim()
                            TypeCode   = $typeCode
                            Forme      = $forme
                        })
                }
            }
            catch { $null = $_.Exception.Message }
            try {
                foreach ($arr in @(Get-CimInstance -ClassName Win32_PhysicalMemoryArray -ErrorAction Stop)) {
                    if ($null -eq $arr) { continue }
                    if ($null -ne $arr.MemoryDevices) { $slots = [int]$arr.MemoryDevices }
                    if ($null -ne $arr.MaxCapacityEx) { $maxKo = [int64]$arr.MaxCapacityEx }
                    elseif ($null -ne $arr.MaxCapacity) { $maxKo = [int64]$arr.MaxCapacity }
                }
            }
            catch { $null = $_.Exception.Message }
            try {
                $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
                foreach ($item in @($os)) {
                    if ($null -eq $item) { continue }
                    if ($null -ne $item.TotalVisibleMemorySize) { $totalKo = [double]$item.TotalVisibleMemorySize }
                    if ($null -ne $item.FreePhysicalMemory) { $libreKo = [double]$item.FreePhysicalMemory }
                }
            }
            catch { $null = $_.Exception.Message }
            try {
                foreach ($page in @(Get-CimInstance -ClassName Win32_PageFileUsage -ErrorAction Stop)) {
                    if ($null -eq $page) { continue }
                    [void]$pages.Add([pscustomobject]@{
                            Nom   = [string]$page.Name
                            AlloueMo = $(if ($null -ne $page.AllocatedBaseSize) { [int]$page.AllocatedBaseSize } else { $null })
                            UtiliseMo = $(if ($null -ne $page.CurrentUsage) { [int]$page.CurrentUsage } else { $null })
                        })
                }
            }
            catch { $null = $_.Exception.Message }
            [pscustomobject]@{
                Barrettes = $barrettes.ToArray()
                Slots     = $slots
                MaxKo     = $maxKo
                TotalKo   = $totalKo
                LibreKo   = $libreKo
                Pages     = $pages.ToArray()
            }
        }
        $barrettes = @()
        $pages = @()
        if ($data) {
            $barrettes = @($data.Barrettes | Where-Object { $null -ne $_ })
            $pages = @($data.Pages | Where-Object { $null -ne $_ })
        }
        if ($null -eq $data -or ($barrettes.Count -eq 0 -and $null -eq $data.TotalKo)) {
            return (ConvertTo-SanteSectionRatee -Id 'ram' -Title 'Mémoire vive' -Source $source -Message 'Mémoire illisible.')
        }
        $pourcent = $null
        if ($null -ne $data.TotalKo -and [double]$data.TotalKo -gt 0 -and $null -ne $data.LibreKo) {
            $pourcent = 100.0 * (1 - ([double]$data.LibreKo / [double]$data.TotalKo))
        }
        $usage = Get-SanteStatutMemoire -PourcentUtilise $pourcent
        $ecart = $false
        $lignes = New-Object System.Collections.Generic.List[object]
        $totalOctets = [int64]0
        foreach ($b in $barrettes) {
            if ($null -ne $b.Taille) { $totalOctets += [int64]$b.Taille }
            $vitesseTxt = 'n/d'
            $confTxt = 'n/d'
            if ($null -ne $b.Vitesse) { $vitesseTxt = [string]$b.Vitesse + ' MHz' }
            if ($null -ne $b.Configuree) { $confTxt = [string]$b.Configuree + ' MHz' }
            if ($null -ne $b.Configuree -and $null -ne $b.Vitesse -and [int]$b.Vitesse -gt 0 -and [int]$b.Configuree -lt ([int]$b.Vitesse * 0.9)) {
                $ecart = $true
            }
            $typeNom = ConvertTo-SanteTypeMemoire -Code $b.TypeCode
            $formeNom = ConvertTo-SanteFormatMemoire -Code $b.Forme
            [void]$lignes.Add(@(
                    [string]$b.Slot,
                    $(if ($null -ne $b.Taille) { Format-SanteGo -Octets $b.Taille } else { 'n/d' }),
                    $confTxt,
                    $vitesseTxt,
                    ([string]$b.Fabricant).Trim(),
                    [string]$b.Reference,
                    $typeNom,
                    $formeNom
                ))
        }
        $vitesse = Get-SanteStatutVitesseMemoire -Ecart $ecart
        $slotsLibres = $null
        if ($null -ne $data.Slots) { $slotsLibres = [int]$data.Slots - $barrettes.Count }
        $recs = New-Object System.Collections.Generic.List[string]
        if ($usage.Recommandation) { [void]$recs.Add([string]$usage.Recommandation) }
        if ($vitesse.Recommandation) { [void]$recs.Add([string]$vitesse.Recommandation) }
        $statutPage = 'info'
        $pageTxt = 'aucun'
        if ($pages.Count -eq 0) {
            $ramGo = 0
            if ($null -ne $data.TotalKo) { $ramGo = [double]$data.TotalKo / 1MB }
            if ($ramGo -gt 0 -and $ramGo -lt 8) {
                $statutPage = 'warning'
                [void]$recs.Add("Aucun fichier d'échange alors que la mémoire est inférieure à 8 Go.")
            }
        }
        else {
            $statutPage = 'ok'
            $morceaux = New-Object System.Collections.Generic.List[string]
            foreach ($page in $pages) {
                [void]$morceaux.Add([string]$page.AlloueMo + ' Mo')
            }
            $pageTxt = $morceaux -join ', '
        }
        $status = Get-SantePireStatut -Statuts @($usage.Status, $vitesse.Status, $statutPage)
        $score = Get-SanteScorePlancher -Scores @($usage.Score, $vitesse.Score)
        if ($status -eq 'ok' -and $null -eq $score) { $score = 100 }
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'Capacité installée' -Value (Format-SanteGo -Octets $totalOctets) -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Utilisation' -Value $(if ($null -ne $pourcent) { (Format-SanteNombre -Nombre $pourcent) + ' %' } else { 'n/d' }) -Status $usage.Status),
            (ConvertTo-SanteMetrique -Label 'Slots libres' -Value $(if ($null -ne $slotsLibres) { [string]$slotsLibres } else { 'n/d' }) -Status 'info'),
            (ConvertTo-SanteMetrique -Label "Fichier d'échange" -Value $pageTxt -Status $statutPage)
        )
        if ($null -ne $data.MaxKo) {
            $metrics += (ConvertTo-SanteMetrique -Label 'Maximum carte' -Value (Format-SanteGo -Octets ([double]$data.MaxKo * 1KB)) -Status 'info')
        }
        $table = ConvertTo-SanteTableau -Title 'Barrettes' -Columns @('Slot', 'Taille', 'Vitesse configurée', 'Vitesse max', 'Fabricant', 'Référence', 'Type', 'Format') -Rows $lignes.ToArray()
        $resume = (Format-SanteGo -Octets $totalOctets) + ' installés'
        if ($null -ne $pourcent) { $resume = $resume + ', ' + (Format-SanteNombre -Nombre $pourcent) + ' % utilisés.' }
        else { $resume = $resume + '.' }
        $faits = @()
        foreach ($verdict in @($usage, $vitesse)) {
            $constat = ConvertTo-SanteConstatSeuil -Verdict $verdict -Evidence 'mémoire'
            if ($constat) { $faits += $constat }
        }
        ConvertTo-SanteSection -Id 'ram' -Title 'Mémoire vive' -Status $status -Score $score -Summary $resume -Recommendations $recs.ToArray() -Metrics $metrics -Tables @($table) -Findings $faits -Source $source
    }
}

function Test-SanteCodeMemoire {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Texte)
    if ([string]::IsNullOrWhiteSpace($Texte)) { return $false }
    foreach ($code in @('0x0000001a', '0x1a', '0x00000050', '0x50', '0x0000000a', '0x0a', '0x0000003b', '0x3b', '0x00000124', '0x124')) {
        $motif = '(?i)(?<![0-9A-Fa-f])' + [regex]::Escape($code) + '\b'
        if ($Texte -match $motif) { return $true }
    }
    $false
}

function Get-SanteVerdictDiagnosticMemoire {
    [CmdletBinding()]
    param($Evenements)
    $resultat = 'aucun'
    foreach ($evt in @($Evenements)) {
        if ($null -eq $evt) { continue }
        $id = 0
        try { $id = [int]$evt.Id } catch { $id = 0 }
        if ($id -ne 1101 -and $id -ne 1201 -and $id -ne 1202) { continue }
        $message = [string]$evt.Message
        if ($id -eq 1202 -or $message -match '(?i)errors were|detected errors|hardware errors|a détecté des erreurs|erreurs ont été détect') {
            return 'erreurs'
        }
        if ($id -eq 1201 -or $message -match '(?i)no errors|did not detect|aucune erreur|n.a détecté aucune') {
            $resultat = 'ok'
        }
        elseif ($id -eq 1101 -and $resultat -eq 'aucun') { $resultat = 'ok' }
    }
    $resultat
}

function Invoke-SanteProgrammeMemoire {
    [CmdletBinding()]
    param()
    $exe = Get-SanteExecutable -Nom 'bcdedit.exe'
    Invoke-SanteProcess -Fichier $exe -Arguments '/bootsequence {memdiag} /addfirst' -Millisecondes 20000
}

function Get-SanteSectionTestMemoire {
    [CmdletBinding()]
    param()
    $source = 'Microsoft-Windows-MemoryDiagnostics-Results 1101/1201/1202, WHEA-Logger 17/18/19/47, BugCheck 1001, Minidump'
    Invoke-SanteGarde -Id 'ram-test' -Title 'Test mémoire' -Source $source -Corps {
        $diag = @()
        $whea = @()
        $bug = @()
        try { $diag = @(Get-SanteEvenementBrut -Journal 'System' -Fournisseur 'Microsoft-Windows-MemoryDiagnostics-Results' -Identifiant @(1101, 1201, 1202) -Jours 3650 -Max 20) } catch { $diag = @() }
        try { $whea = @(Get-SanteEvenementBrut -Journal 'System' -Fournisseur 'Microsoft-Windows-WHEA-Logger' -Identifiant @(17, 18, 19, 47) -Jours 30 -Max 30) } catch { $whea = @() }
        try { $bug = @(Get-SanteEvenementBrut -Journal 'System' -Fournisseur 'Microsoft-Windows-WER-SystemErrorReporting' -Identifiant @(1001) -Jours 30 -Max 20) } catch { $bug = @() }
        $resultat = Get-SanteVerdictDiagnosticMemoire -Evenements $diag
        $nonCorrige = $false
        $corrige = $false
        foreach ($evt in $whea) {
            if ($null -eq $evt) { continue }
            $id = [int]$evt.Id
            if ($id -eq 18) { $nonCorrige = $true }
            elseif ($id -eq 17 -or $id -eq 19 -or $id -eq 47) { $corrige = $true }
        }
        $bugMem = $false
        foreach ($evt in $bug) {
            if ($null -eq $evt) { continue }
            if (Test-SanteCodeMemoire -Texte ([string]$evt.Message)) { $bugMem = $true }
        }
        $verdict = Get-SanteStatutTestMemoire -Resultat $resultat -WheaNonCorrige $nonCorrige -WheaCorrige $corrige -BugcheckMemoire $bugMem
        $recs = @()
        if ($verdict.Recommandation) { $recs += [string]$verdict.Recommandation }
        $programme = 'non demandé'
        $statutProgramme = 'info'
        if ($script:SanteMemoireTest) {
            $admin = $false
            try { $admin = [bool](Test-SanteAdministrator) } catch { $admin = $false }
            if (-not $admin) {
                $programme = 'droits administrateur requis'
                $statutProgramme = 'warning'
                $recs += "Le test mémoire n'a pas été programmé : droits administrateur requis."
            }
            else {
                try {
                    $null = Invoke-SanteProgrammeMemoire
                    $programme = 'programmé au prochain démarrage'
                    $statutProgramme = 'info'
                    $recs += 'Un test mémoire Windows est programmé au prochain démarrage. Le PC redémarrera sur le diagnostic.'
                }
                catch {
                    $programme = 'échec'
                    $statutProgramme = 'warning'
                    $recs += ('Programmation du test mémoire impossible : ' + (Get-SanteTexteCourt -Texte ([string]$_.Exception.Message) -Max 180))
                }
            }
        }
        $status = $verdict.Status
        if ($statutProgramme -eq 'warning' -and $status -eq 'ok') { $status = 'warning' }
        if ($statutProgramme -eq 'warning' -and ($status -eq 'info' -or $status -eq 'skipped')) { $status = 'warning' }
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'Diagnostic Windows' -Value $resultat -Status $(if ($resultat -eq 'erreurs') { 'critical' } elseif ($resultat -eq 'ok') { 'ok' } else { 'info' })),
            (ConvertTo-SanteMetrique -Label 'WHEA mémoire' -Value (([string]@($whea).Count) + ' événement(s)') -Status $(if ($nonCorrige) { 'critical' } elseif ($corrige) { 'warning' } else { 'ok' })),
            (ConvertTo-SanteMetrique -Label 'BugCheck mémoire' -Value $(if ($bugMem) { 'oui' } else { 'non' }) -Status $(if ($bugMem) { 'critical' } else { 'ok' })),
            (ConvertTo-SanteMetrique -Label 'Programmation' -Value $programme -Status $statutProgramme)
        )
        $faits = @()
        $constat = ConvertTo-SanteConstatSeuil -Verdict $verdict -Evidence 'journaux mémoire'
        if ($constat) { $faits = @($constat) }
        $resume = 'Diagnostic : ' + $resultat + '. WHEA ciblés : ' + [string]@($whea).Count + '.'
        ConvertTo-SanteSection -Id 'ram-test' -Title 'Test mémoire' -Status $status -Score $verdict.Score -Summary $resume -Recommendations (Get-SanteListeTexte -Valeurs $recs) -Metrics $metrics -Findings $faits -Source $source
    }
}

function Get-SanteSectionStockage {
    [CmdletBinding()]
    param()
    $source = 'Get-PhysicalDisk, Get-Disk, Get-Partition, Get-Volume, fsutil behavior query DisableDeleteNotify'
    Invoke-SanteGarde -Id 'storage' -Title 'Stockage' -Source $source -Corps {
        $volumes = @()
        try { $volumes = @(Get-SanteVolumes) } catch { $volumes = @() }
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai) -Action {
            $disques = New-Object System.Collections.Generic.List[object]
            $physiques = New-Object System.Collections.Generic.List[object]
            $partitions = New-Object System.Collections.Generic.List[object]
            try {
                foreach ($d in @(Get-Disk -ErrorAction Stop)) {
                    if ($null -eq $d) { continue }
                    [void]$disques.Add([pscustomobject]@{
                            Numero    = [string]$d.Number
                            Nom       = [string]$d.FriendlyName
                            Sante     = [string]$d.HealthStatus
                            Operation = [string]$d.OperationalStatus
                            Style     = [string]$d.PartitionStyle
                            Taille    = $(if ($null -ne $d.Size) { [int64]$d.Size } else { $null })
                            Bus       = [string]$d.BusType
                        })
                }
            }
            catch { $null = $_.Exception.Message }
            try {
                foreach ($d in @(Get-PhysicalDisk -ErrorAction Stop)) {
                    if ($null -eq $d) { continue }
                    [void]$physiques.Add([pscustomobject]@{
                            Nom       = [string]$d.FriendlyName
                            Media     = [string]$d.MediaType
                            Sante     = [string]$d.HealthStatus
                            Operation = [string]$d.OperationalStatus
                            Bus       = [string]$d.BusType
                            Taille    = $(if ($null -ne $d.Size) { [int64]$d.Size } else { $null })
                        })
                }
            }
            catch { $null = $_.Exception.Message }
            try {
                foreach ($p in @(Get-Partition -ErrorAction Stop)) {
                    if ($null -eq $p) { continue }
                    [void]$partitions.Add([pscustomobject]@{
                            Disque = [string]$p.DiskNumber
                            Numero = [string]$p.PartitionNumber
                            Lettre = [string]$p.DriveLetter
                            Type   = [string]$p.Type
                            Taille = $(if ($null -ne $p.Size) { [int64]$p.Size } else { $null })
                        })
                }
            }
            catch { $null = $_.Exception.Message }
            [pscustomobject]@{
                Disques    = $disques.ToArray()
                Physiques  = $physiques.ToArray()
                Partitions = $partitions.ToArray()
            }
        }
        $trimTexte = ''
        try {
            $exe = Get-SanteExecutable -Nom 'fsutil.exe'
            $trimTexte = [string](Invoke-SanteProcess -Fichier $exe -Arguments 'behavior query DisableDeleteNotify' -Millisecondes 15000)
        }
        catch { $trimTexte = '' }
        $trim = ConvertFrom-SanteTrim -Texte $trimTexte
        $trimVerdict = Get-SanteStatutTrim -Valeur $trim.Ntfs
        $etats = New-Object System.Collections.Generic.List[string]
        $scores = New-Object System.Collections.Generic.List[object]
        $recs = New-Object System.Collections.Generic.List[string]
        $faits = New-Object System.Collections.Generic.List[object]
        [void]$etats.Add([string]$trimVerdict.Status)
        [void]$scores.Add($trimVerdict.Score)
        if ($trimVerdict.Recommandation) { [void]$recs.Add([string]$trimVerdict.Recommandation) }
        $constatTrim = ConvertTo-SanteConstatSeuil -Verdict $trimVerdict -Evidence 'DisableDeleteNotify'
        if ($constatTrim) { [void]$faits.Add($constatTrim) }
        $lignesVol = New-Object System.Collections.Generic.List[object]
        foreach ($volume in @($volumes)) {
            if ($null -eq $volume) { continue }
            $pourcent = 100.0 * $volume.Libre / $volume.Taille
            $espace = Get-SanteStatutEspaceDisque -PourcentLibre $pourcent -OctetsLibres $volume.Libre -Systeme ([bool]$volume.Systeme)
            [void]$etats.Add([string]$espace.Status)
            [void]$scores.Add($espace.Score)
            if ($espace.Recommandation) { [void]$recs.Add([string]$espace.Recommandation) }
            $constat = ConvertTo-SanteConstatSeuil -Verdict $espace -Evidence ($volume.Lettre + ':')
            if ($constat) { [void]$faits.Add($constat) }
            [void]$lignesVol.Add(@(
                    ($volume.Lettre + ':'),
                    (Format-SanteGo -Octets $volume.Libre),
                    (Format-SanteGo -Octets $volume.Taille),
                    ((Format-SanteNombre -Nombre $pourcent) + ' %'),
                    $(if ($volume.Systeme) { 'oui' } else { 'non' })
                ))
        }
        $lignesDisque = New-Object System.Collections.Generic.List[object]
        $physiques = @()
        $partitions = @()
        if ($data) {
            $physiques = @($data.Physiques | Where-Object { $null -ne $_ })
            $partitions = @($data.Partitions | Where-Object { $null -ne $_ })
            foreach ($disque in @($data.Disques)) {
                if ($null -eq $disque) { continue }
                $sante = [string]$disque.Sante
                $op = [string]$disque.Operation
                $st = 'ok'
                if ($sante -eq 'Unhealthy' -or $op -match '(?i)Lost Communication|Failed') { $st = 'critical' }
                elseif ($sante -eq 'Warning' -or ($op -and $op -ne 'Online' -and $op -ne 'OK')) { $st = 'warning' }
                [void]$etats.Add($st)
                [void]$lignesDisque.Add(@([string]$disque.Numero, [string]$disque.Nom, $sante, $op, [string]$disque.Style, [string]$disque.Bus))
            }
        }
        foreach ($phys in $physiques) {
            $sante = [string]$phys.Sante
            $st = 'info'
            if ($sante -eq 'Healthy') { $st = 'ok' }
            elseif ($sante -eq 'Unhealthy') { $st = 'critical' }
            elseif ($sante -eq 'Warning') { $st = 'warning' }
            [void]$etats.Add($st)
        }
        if ($etats.Count -eq 0) {
            return (ConvertTo-SanteSectionRatee -Id 'storage' -Title 'Stockage' -Source $source -Message 'Stockage illisible.')
        }
        $status = Get-SantePireStatut -Statuts $etats.ToArray()
        $score = Get-SanteScorePlancher -Scores $scores.ToArray()
        if ($status -eq 'critical' -and ($null -eq $score -or $score -gt 30)) { $score = 30 }
        if ($status -eq 'warning' -and ($null -eq $score -or $score -gt 55)) { $score = 55 }
        if ($status -eq 'ok' -and $null -eq $score) { $score = 100 }
        $trimTxt = 'n/d'
        if ($null -ne $trim.Ntfs) {
            if ([int]$trim.Ntfs -eq 0) { $trimTxt = 'activé (NTFS)' }
            elseif ([int]$trim.Ntfs -eq 1) { $trimTxt = 'désactivé (NTFS)' }
            else { $trimTxt = [string]$trim.Ntfs }
        }
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'Volumes' -Value ([string]@($volumes).Count) -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Disques physiques' -Value ([string]$physiques.Count) -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Partitions' -Value ([string]$partitions.Count) -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'TRIM NTFS' -Value $trimTxt -Status $trimVerdict.Status)
        )
        $tables = @(
            (ConvertTo-SanteTableau -Title 'Volumes' -Columns @('Lecteur', 'Libre', 'Taille', 'Libre %', 'Système') -Rows $lignesVol.ToArray()),
            (ConvertTo-SanteTableau -Title 'Disques' -Columns @('N°', 'Nom', 'Santé', 'État', 'Partition', 'Bus') -Rows $lignesDisque.ToArray())
        )
        $resume = [string]@($volumes).Count + ' volume(s), TRIM ' + $trimTxt + '.'
        ConvertTo-SanteSection -Id 'storage' -Title 'Stockage' -Status $status -Score $score -Summary $resume -Recommendations (Get-SanteListeTexte -Valeurs $recs.ToArray()) -Metrics $metrics -Tables $tables -Findings $faits.ToArray() -Raw (Get-SanteTexteCourt -Texte $trimTexte -Max 2000) -Source $source
    }
}

function Get-SanteSectionSmart {
    [CmdletBinding()]
    param()
    $source = 'Get-PhysicalDisk, Get-StorageReliabilityCounter'
    Invoke-SanteGarde -Id 'smart' -Title 'Fiabilité des disques' -Source $source -Corps {
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai) -Action {
            $liste = New-Object System.Collections.Generic.List[object]
            foreach ($disque in @(Get-PhysicalDisk -ErrorAction Stop)) {
                if ($null -eq $disque) { continue }
                $compteur = $null
                try { $compteur = Get-StorageReliabilityCounter -PhysicalDisk $disque -ErrorAction Stop } catch { $compteur = $null }
                $usure = $null
                $temp = $null
                $lect = $null
                $ecr = $null
                $heures = $null
                if ($compteur) {
                    if ($null -ne $compteur.Wear) { $usure = [double]$compteur.Wear }
                    if ($null -ne $compteur.Temperature) { $temp = [double]$compteur.Temperature }
                    if ($null -ne $compteur.ReadErrorsUncorrected) { $lect = [int64]$compteur.ReadErrorsUncorrected }
                    if ($null -ne $compteur.WriteErrorsUncorrected) { $ecr = [int64]$compteur.WriteErrorsUncorrected }
                    if ($null -ne $compteur.PowerOnHours) { $heures = [int64]$compteur.PowerOnHours }
                }
                $predit = ([string]$disque.HealthStatus -eq 'Unhealthy')
                if ($compteur -and $compteur.PSObject.Properties['PredictFailure'] -and $compteur.PredictFailure) { $predit = $true }
                [void]$liste.Add([pscustomobject]@{
                        Nom      = [string]$disque.FriendlyName
                        Media    = [string]$disque.MediaType
                        Sante    = [string]$disque.HealthStatus
                        Usure    = $usure
                        Temp     = $temp
                        Lectures = $lect
                        Ecritures = $ecr
                        Heures   = $heures
                        Predit   = [bool]$predit
                        Compteur = [bool]($null -ne $compteur)
                    })
            }
            [pscustomobject]@{ Items = $liste.ToArray() }
        }
        $items = @()
        if ($data) { $items = @($data.Items | Where-Object { $null -ne $_ }) }
        $avec = @($items | Where-Object { $_.Compteur })
        if ($avec.Count -eq 0) {
            $message = 'Compteurs de fiabilité non exposés.'
            $recsSmart = @()
            $adminSmart = $false
            try { $adminSmart = [bool](Test-SanteAdministrator) } catch { $adminSmart = $false }
            if (-not $adminSmart) {
                $message = 'Compteurs SMART non lus. Une session administrateur est souvent nécessaire.'
                $recsSmart = @("Relancer Santé PC dans une session administrateur pour lire l'usure et les erreurs disque.")
            }
            return (ConvertTo-SanteSection -Id 'smart' -Title 'Fiabilité des disques' -Status 'skipped' -Score $null -Summary $message -Recommendations $recsSmart -Source $source)
        }
        $etats = New-Object System.Collections.Generic.List[string]
        $scores = New-Object System.Collections.Generic.List[object]
        $recs = New-Object System.Collections.Generic.List[string]
        $faits = New-Object System.Collections.Generic.List[object]
        $lignes = New-Object System.Collections.Generic.List[object]
        foreach ($item in $avec) {
            $verdict = Get-SanteStatutSmart -Present:$true -Usure $item.Usure -Lectures $item.Lectures -Ecritures $item.Ecritures -EchecPredit:([bool]$item.Predit) -Temperature $item.Temp
            [void]$etats.Add([string]$verdict.Status)
            [void]$scores.Add($verdict.Score)
            if ($verdict.Recommandation) { [void]$recs.Add([string]$item.Nom + ' : ' + [string]$verdict.Recommandation) }
            $constat = ConvertTo-SanteConstatSeuil -Verdict $verdict -Evidence ([string]$item.Nom)
            if ($constat) { [void]$faits.Add($constat) }
            [void]$lignes.Add(@(
                    [string]$item.Nom,
                    [string]$item.Media,
                    $(if ($null -ne $item.Usure) { (Format-SanteNombre -Nombre ([double]$item.Usure)) + ' %' } else { 'n/d' }),
                    $(if ($null -ne $item.Temp) { (Format-SanteNombre -Nombre ([double]$item.Temp)) + ' °C' } else { 'n/d' }),
                    [string]$item.Lectures,
                    [string]$item.Ecritures,
                    [string]$item.Heures,
                    [string]$item.Sante
                ))
        }
        $status = Get-SantePireStatut -Statuts $etats.ToArray()
        $score = Get-SanteScorePlancher -Scores $scores.ToArray()
        $table = ConvertTo-SanteTableau -Title 'Compteurs' -Columns @('Disque', 'Média', 'Usure', 'Température', 'Lectures non corrigées', 'Écritures non corrigées', 'Heures', 'Santé') -Rows $lignes.ToArray()
        ConvertTo-SanteSection -Id 'smart' -Title 'Fiabilité des disques' -Status $status -Score $score -Summary ([string]$avec.Count + ' disque(s) avec compteurs de fiabilité.') -Recommendations (Get-SanteListeTexte -Valeurs $recs.ToArray()) -Tables @($table) -Findings $faits.ToArray() -Source $source
    }
}

function Get-SanteSectionGraphique {
    [CmdletBinding()]
    param()
    $source = 'Get-CimInstance Win32_VideoController'
    Invoke-SanteGarde -Id 'gpu' -Title 'Carte graphique' -Source $source -Corps {
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai) -Action {
            $liste = New-Object System.Collections.Generic.List[object]
            foreach ($gpu in @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop)) {
                if ($null -eq $gpu) { continue }
                $date = ''
                if ($gpu.DriverDate) {
                    try { $date = ([datetime]$gpu.DriverDate).ToString('yyyy-MM-dd') } catch { $date = '' }
                }
                $ram = $null
                if ($null -ne $gpu.AdapterRAM) {
                    $valeur = [int64]$gpu.AdapterRAM
                    if ($valeur -gt 0 -and $valeur -lt 4200000000) { $ram = $valeur }
                }
                [void]$liste.Add([pscustomobject]@{
                        Nom      = [string]$gpu.Name
                        Version  = [string]$gpu.DriverVersion
                        Date     = $date
                        Statut   = [string]$gpu.Status
                        Ram      = $ram
                        Mode     = [string]$gpu.VideoModeDescription
                    })
            }
            [pscustomobject]@{ Items = $liste.ToArray() }
        }
        $items = @()
        if ($data) { $items = @($data.Items | Where-Object { $null -ne $_ -and $_.Nom }) }
        if ($items.Count -eq 0) {
            return (ConvertTo-SanteSectionRatee -Id 'gpu' -Title 'Carte graphique' -Source $source -Message 'Contrôleur vidéo illisible.')
        }
        $etats = New-Object System.Collections.Generic.List[string]
        $scores = New-Object System.Collections.Generic.List[object]
        $recs = New-Object System.Collections.Generic.List[string]
        $faits = New-Object System.Collections.Generic.List[object]
        $lignes = New-Object System.Collections.Generic.List[object]
        foreach ($item in $items) {
            $age = $null
            if ($item.Date) {
                try { $age = ((Get-Date) - [datetime]$item.Date).TotalDays } catch { $age = $null }
            }
            $ageVerdict = Get-SanteStatutPiloteAge -AgeJours $age
            $st = [string]$ageVerdict.Status
            if ($item.Statut -and $item.Statut -ne 'OK') { $st = 'warning' }
            [void]$etats.Add($st)
            [void]$scores.Add($ageVerdict.Score)
            if ($ageVerdict.Recommandation) { [void]$recs.Add([string]$item.Nom + ' : ' + [string]$ageVerdict.Recommandation) }
            $constat = ConvertTo-SanteConstatSeuil -Verdict $ageVerdict -Evidence ([string]$item.Nom)
            if ($constat) { [void]$faits.Add($constat) }
            $ramTxt = 'non exposée (limite WMI)'
            if ($null -ne $item.Ram) { $ramTxt = Format-SanteGo -Octets $item.Ram }
            [void]$lignes.Add(@([string]$item.Nom, [string]$item.Version, [string]$item.Date, [string]$item.Statut, $ramTxt, [string]$item.Mode))
        }
        $status = Get-SantePireStatut -Statuts $etats.ToArray()
        $score = Get-SanteScorePlancher -Scores $scores.ToArray()
        if ($status -eq 'ok' -and $null -eq $score) { $score = 100 }
        $table = ConvertTo-SanteTableau -Title 'Contrôleurs' -Columns @('Nom', 'Pilote', 'Date', 'Statut', 'Mémoire', 'Mode') -Rows $lignes.ToArray()
        $premier = $items[0]
        ConvertTo-SanteSection -Id 'gpu' -Title 'Carte graphique' -Status $status -Score $score -Summary ([string]$premier.Nom + ', pilote ' + [string]$premier.Version + '.') -Recommendations (Get-SanteListeTexte -Valeurs $recs.ToArray()) -Tables @($table) -Findings $faits.ToArray() -Source $source
    }
}

function Get-SanteSectionBatterie {
    [CmdletBinding()]
    param()
    $source = 'powercfg /batteryreport /xml, Win32_Battery, BatteryStaticData, BatteryFullChargedCapacity, BatteryCycleCount'
    Invoke-SanteGarde -Id 'battery' -Title 'Batterie' -Source $source -Corps {
        $xmlItems = @()
        $brut = ''
        if (-not $script:SanteModeTest) {
            $dest = Join-Path $env:TEMP 'sante-battery-report.xml'
            try {
                $exe = Get-SanteExecutable -Nom 'powercfg.exe'
                $arguments = '/batteryreport /xml /output "' + $dest + '"'
                $brut = [string](Invoke-SanteProcess -Fichier $exe -Arguments $arguments -Millisecondes 40000)
                if (Test-Path -LiteralPath $dest -ErrorAction SilentlyContinue) {
                    $brutXml = [IO.File]::ReadAllText($dest)
                    $xmlItems = @(ConvertFrom-SanteBatterieXml -Texte $brutXml)
                    Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue
                }
            }
            catch { $brut = [string]$_.Exception.Message }
        }
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai) -Action {
            $bats = New-Object System.Collections.Generic.List[object]
            $prevues = @()
            $pleines = @()
            $cycles = @()
            try { $prevues = @(Get-CimInstance -Namespace 'root\wmi' -ClassName BatteryStaticData -ErrorAction Stop) } catch { $prevues = @() }
            try { $pleines = @(Get-CimInstance -Namespace 'root\wmi' -ClassName BatteryFullChargedCapacity -ErrorAction Stop) } catch { $pleines = @() }
            try { $cycles = @(Get-CimInstance -Namespace 'root\wmi' -ClassName BatteryCycleCount -ErrorAction Stop) } catch { $cycles = @() }
            try {
                $i = 0
                foreach ($bat in @(Get-CimInstance -ClassName Win32_Battery -ErrorAction Stop)) {
                    if ($null -eq $bat) { continue }
                    $design = $null
                    $plein = $null
                    $cycle = $null
                    if ($i -lt @($prevues).Count -and $null -ne $prevues[$i].DesignedCapacity) { $design = [double]$prevues[$i].DesignedCapacity }
                    if ($null -eq $design -and $null -ne $bat.DesignCapacity) { $design = [double]$bat.DesignCapacity }
                    if ($i -lt @($pleines).Count -and $null -ne $pleines[$i].FullChargedCapacity) { $plein = [double]$pleines[$i].FullChargedCapacity }
                    if ($null -eq $plein -and $null -ne $bat.FullChargeCapacity) { $plein = [double]$bat.FullChargeCapacity }
                    if ($i -lt @($cycles).Count -and $null -ne $cycles[$i].CycleCount) { $cycle = [int]$cycles[$i].CycleCount }
                    $charge = $null
                    if ($null -ne $bat.EstimatedChargeRemaining) { $charge = [int]$bat.EstimatedChargeRemaining }
                    [void]$bats.Add([pscustomobject]@{ Design = $design; Plein = $plein; Cycles = $cycle; Charge = $charge })
                    $i++
                }
            }
            catch { $null = $_.Exception.Message }
            [pscustomobject]@{ Items = $bats.ToArray() }
        }
        $items = @()
        if ($data) { $items = @($data.Items | Where-Object { $null -ne $_ }) }
        if ($items.Count -eq 0 -and $xmlItems.Count -eq 0) {
            return (ConvertTo-SanteSection -Id 'battery' -Title 'Batterie' -Status 'skipped' -Score $null -Summary 'Aucune batterie.' -Source $source)
        }
        if ($xmlItems.Count -gt 0) {
            $items = @()
            foreach ($xml in $xmlItems) {
                $design = $null
                $plein = $null
                $cycle = $null
                if ($xml.Design) { $design = [double]$xml.Design }
                if ($xml.Full) { $plein = [double]$xml.Full }
                if ($xml.Cycles) { $cycle = [int]$xml.Cycles }
                $items += [pscustomobject]@{ Design = $design; Plein = $plein; Cycles = $cycle; Charge = $null; Chimie = [string]$xml.Chemistry }
            }
        }
        $etats = New-Object System.Collections.Generic.List[string]
        $scores = New-Object System.Collections.Generic.List[object]
        $recs = New-Object System.Collections.Generic.List[string]
        $faits = New-Object System.Collections.Generic.List[object]
        $lignes = New-Object System.Collections.Generic.List[object]
        $iBat = 0
        foreach ($item in $items) {
            $iBat++
            $usure = $null
            $impossible = $false
            if ($null -ne $item.Design -and [double]$item.Design -gt 0 -and $null -ne $item.Plein) {
                if ([double]$item.Plein -le 0) { $impossible = $true }
                else { $usure = 1 - ([double]$item.Plein / [double]$item.Design) }
            }
            $verdict = Get-SanteStatutUsureBatterie -Usure $usure -ChargeImpossible:$impossible -Cycles $item.Cycles
            [void]$etats.Add([string]$verdict.Status)
            [void]$scores.Add($verdict.Score)
            if ($verdict.Recommandation) { [void]$recs.Add([string]$verdict.Recommandation) }
            $constat = ConvertTo-SanteConstatSeuil -Verdict $verdict -Evidence ('batterie ' + [string]$iBat)
            if ($constat) { [void]$faits.Add($constat) }
            $usureTxt = 'n/d'
            if ($null -ne $usure) { $usureTxt = (Format-SanteNombre -Nombre ([double]$usure * 100)) + ' %' }
            [void]$lignes.Add(@(
                    [string]$iBat,
                    [string]$item.Chimie,
                    [string]$item.Design,
                    [string]$item.Plein,
                    $usureTxt,
                    [string]$item.Cycles,
                    [string]$item.Charge
                ))
        }
        $status = Get-SantePireStatut -Statuts $etats.ToArray()
        $score = Get-SanteScorePlancher -Scores $scores.ToArray()
        $table = ConvertTo-SanteTableau -Title 'Batteries' -Columns @('N°', 'Chimie', 'Capacité prévue', 'Pleine charge', 'Usure', 'Cycles', 'Charge %') -Rows $lignes.ToArray()
        ConvertTo-SanteSection -Id 'battery' -Title 'Batterie' -Status $status -Score $score -Summary ([string]$items.Count + ' batterie(s) lue(s).') -Recommendations (Get-SanteListeTexte -Valeurs $recs.ToArray()) -Tables @($table) -Findings $faits.ToArray() -Raw (Get-SanteTexteCourt -Texte $brut -Max 1500) -Source $source
    }
}

function Get-SanteSectionThermique {
    [CmdletBinding()]
    param()
    $source = 'Get-CimInstance MSAcpi_ThermalZoneTemperature, Win32_TemperatureProbe, Win32_Fan'
    Invoke-SanteGarde -Id 'thermal' -Title 'Températures' -Source $source -Corps {
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai) -Action {
            $zones = New-Object System.Collections.Generic.List[object]
            try {
                foreach ($zone in @(Get-CimInstance -Namespace 'root\wmi' -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop)) {
                    if ($null -eq $zone -or $null -eq $zone.CurrentTemperature) { continue }
                    $celsius = ([double]$zone.CurrentTemperature / 10) - 273.15
                    if ($celsius -lt -20 -or $celsius -gt 150) { continue }
                    [void]$zones.Add([pscustomobject]@{ Nom = [string]$zone.InstanceName; Celsius = $celsius })
                }
            }
            catch { $null = $_.Exception.Message }
            try {
                foreach ($sonde in @(Get-CimInstance -ClassName Win32_TemperatureProbe -ErrorAction Stop)) {
                    if ($null -eq $sonde -or $null -eq $sonde.CurrentReading) { continue }
                    if ([int]$sonde.CurrentReading -le 0) { continue }
                    [void]$zones.Add([pscustomobject]@{ Nom = [string]$sonde.Name; Celsius = [double]$sonde.CurrentReading })
                }
            }
            catch { $null = $_.Exception.Message }
            $vents = 0
            try {
                foreach ($vent in @(Get-CimInstance -ClassName Win32_Fan -ErrorAction Stop)) {
                    if ($null -eq $vent -or $null -eq $vent.DesiredSpeed) { continue }
                    if ([int]$vent.DesiredSpeed -gt 0) { $vents++ }
                }
            }
            catch { $null = $_.Exception.Message }
            [pscustomobject]@{ Zones = $zones.ToArray(); Vents = $vents }
        }
        $zones = @()
        $vents = 0
        if ($data) {
            $zones = @($data.Zones | Where-Object { $null -ne $_ })
            $vents = [int]$data.Vents
        }
        if ($zones.Count -eq 0) {
            $resume = "Aucune sonde de température n'est exposée par Windows."
            if ($vents -gt 0) { $resume = $resume + ' Ventilateurs lus : ' + [string]$vents + '.' }
            return (ConvertTo-SanteSection -Id 'thermal' -Title 'Températures' -Status 'skipped' -Score $null -Summary $resume -Recommendations @("L'absence de sonde ACPI n'est pas un défaut. Les températures du processeur ou du circuit graphique ne sont pas lues par WMI sur la plupart des PC.") -Source $source)
        }
        $pireC = $null
        $etats = New-Object System.Collections.Generic.List[string]
        $scores = New-Object System.Collections.Generic.List[object]
        $recs = New-Object System.Collections.Generic.List[string]
        $lignes = New-Object System.Collections.Generic.List[object]
        foreach ($zone in $zones) {
            $verdict = Get-SanteStatutTemperature -Celsius $zone.Celsius
            [void]$etats.Add([string]$verdict.Status)
            [void]$scores.Add($verdict.Score)
            if ($verdict.Recommandation) { [void]$recs.Add([string]$verdict.Recommandation) }
            if ($null -eq $pireC -or [double]$zone.Celsius -gt $pireC) { $pireC = [double]$zone.Celsius }
            [void]$lignes.Add(@([string]$zone.Nom, (Format-SanteNombre -Nombre ([double]$zone.Celsius)) + ' °C'))
        }
        $status = Get-SantePireStatut -Statuts $etats.ToArray()
        $score = Get-SanteScorePlancher -Scores $scores.ToArray()
        $table = ConvertTo-SanteTableau -Title 'Sondes' -Columns @('Nom', 'Température') -Rows $lignes.ToArray()
        ConvertTo-SanteSection -Id 'thermal' -Title 'Températures' -Status $status -Score $score -Summary ('Sonde la plus haute : ' + (Format-SanteNombre -Nombre $pireC) + ' °C.') -Recommendations (Get-SanteListeTexte -Valeurs $recs.ToArray()) -Tables @($table) -Source $source
    }
}

function Get-SanteSectionReseau {
    [CmdletBinding()]
    param()
    $source = 'Get-NetAdapter, Get-NetIPConfiguration, Get-NetAdapterStatistics, netsh wlan show interfaces, TCP 443, résolution DNS'
    Invoke-SanteGarde -Id 'network' -Title 'Réseau' -Source $source -Corps {
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai) -Action {
            $cartes = New-Object System.Collections.Generic.List[object]
            try {
                foreach ($carte in @(Get-NetAdapter -ErrorAction Stop)) {
                    if ($null -eq $carte) { continue }
                    $erreurs = 0
                    try {
                        $stats = Get-NetAdapterStatistics -Name $carte.Name -ErrorAction Stop
                        if ($stats) {
                            foreach ($prop in @('ReceivedPacketErrors', 'OutboundPacketErrors', 'ReceivedDiscardedPackets', 'OutboundDiscardedPackets')) {
                                if ($stats.PSObject.Properties[$prop] -and $null -ne $stats.$prop) { $erreurs += [int64]$stats.$prop }
                            }
                        }
                    }
                    catch { $null = $_.Exception.Message }
                    $ipv4 = ''
                    try {
                        $ip = Get-NetIPConfiguration -InterfaceIndex $carte.ifIndex -ErrorAction Stop
                        if ($ip -and $ip.IPv4Address) {
                            $adresses = @($ip.IPv4Address | ForEach-Object { [string]$_.IPAddress })
                            $ipv4 = $adresses -join ', '
                        }
                    }
                    catch { $null = $_.Exception.Message }
                    [void]$cartes.Add([pscustomobject]@{
                            Nom     = [string]$carte.Name
                            Desc    = [string]$carte.InterfaceDescription
                            Statut  = [string]$carte.Status
                            Vitesse = [string]$carte.LinkSpeed
                            Ipv4    = $ipv4
                            Erreurs = $erreurs
                        })
                }
            }
            catch { $null = $_.Exception.Message }
            [pscustomobject]@{ Cartes = $cartes.ToArray() }
        }
        $internet = $null
        $dns = $null
        if (-not $script:SanteModeTest) {
            $sonde = Invoke-SanteBorne -Millisecondes 12000 -Action {
                $okInternet = $false
                $okDns = $false
                $client = $null
                try {
                    $client = New-Object System.Net.Sockets.TcpClient
                    $iar = $client.BeginConnect('www.microsoft.com', 443, $null, $null)
                    if ($iar.AsyncWaitHandle.WaitOne(4000, $false)) {
                        $client.EndConnect($iar)
                        $okInternet = $true
                    }
                }
                catch { $okInternet = $false }
                finally { if ($client) { $client.Close() } }
                try {
                    $tache = [System.Net.Dns]::GetHostAddressesAsync('www.microsoft.com')
                    if ($tache.Wait(4000) -and -not $tache.IsFaulted -and @($tache.Result).Count -gt 0) { $okDns = $true }
                }
                catch { $okDns = $false }
                [pscustomobject]@{ Internet = $okInternet; Dns = $okDns }
            }
            if ($sonde) {
                $internet = [bool]$sonde.Internet
                $dns = [bool]$sonde.Dns
            }
        }
        $wifiTexte = ''
        try {
            $exe = Get-SanteExecutable -Nom 'netsh.exe'
            $wifiTexte = [string](Invoke-SanteProcess -Fichier $exe -Arguments 'wlan show interfaces' -Millisecondes 12000)
        }
        catch { $wifiTexte = '' }
        $wifi = ConvertFrom-SanteWifi -Texte $wifiTexte
        $cartes = @()
        if ($data) { $cartes = @($data.Cartes | Where-Object { $null -ne $_ }) }
        $lien = $false
        $erreurs = 0
        $lignes = New-Object System.Collections.Generic.List[object]
        foreach ($carte in $cartes) {
            if ($carte.Statut -eq 'Up') { $lien = $true }
            $erreurs += [int64]$carte.Erreurs
            [void]$lignes.Add(@([string]$carte.Nom, [string]$carte.Statut, [string]$carte.Vitesse, [string]$carte.Ipv4, [string]$carte.Erreurs))
        }
        $verdict = Get-SanteStatutReseau -LienActif $lien -Internet $internet -Dns $dns -Erreurs ([int]$erreurs)
        $recs = @()
        if ($verdict.Recommandation) { $recs += [string]$verdict.Recommandation }
        $signalStatut = 'info'
        $signalTxt = 'pas de Wi-Fi'
        if ($wifi.Present -and $null -ne $wifi.Signal) {
            $signalTxt = [string]$wifi.Signal + ' %'
            if ([int]$wifi.Signal -lt 40) {
                $signalStatut = 'warning'
                $recs += 'Le signal Wi-Fi est inférieur à 40 % : rapprocher le PC du point d accès.'
            }
            else { $signalStatut = 'ok' }
        }
        $status = Get-SantePireStatut -Statuts @($verdict.Status, $signalStatut)
        $score = $verdict.Score
        if ($signalStatut -eq 'warning' -and ($null -eq $score -or $score -gt 60)) { $score = 60 }
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'Lien actif' -Value $(if ($lien) { 'oui' } else { 'non' }) -Status $(if ($lien) { 'ok' } else { 'warning' })),
            (ConvertTo-SanteMetrique -Label 'Internet TCP 443' -Value $(if ($null -eq $internet) { 'non testé' } elseif ($internet) { 'oui' } else { 'non' }) -Status $(if ($null -eq $internet) { 'info' } elseif ($internet) { 'ok' } else { 'warning' })),
            (ConvertTo-SanteMetrique -Label 'DNS' -Value $(if ($null -eq $dns) { 'non testé' } elseif ($dns) { 'oui' } else { 'non' }) -Status $(if ($null -eq $dns) { 'info' } elseif ($dns) { 'ok' } else { 'warning' })),
            (ConvertTo-SanteMetrique -Label 'Erreurs cartes' -Value ([string]$erreurs) -Status $(if ($erreurs -gt 100) { 'critical' } elseif ($erreurs -gt 0) { 'warning' } else { 'ok' })),
            (ConvertTo-SanteMetrique -Label 'Wi-Fi' -Value ($(if ($wifi.Ssid) { $wifi.Ssid + ' ' } else { '' }) + $signalTxt) -Status $signalStatut)
        )
        $table = ConvertTo-SanteTableau -Title 'Adaptateurs' -Columns @('Nom', 'État', 'Vitesse', 'IPv4', 'Erreurs') -Rows $lignes.ToArray()
        $faits = @()
        $constat = ConvertTo-SanteConstatSeuil -Verdict $verdict -Evidence 'réseau'
        if ($constat) { $faits = @($constat) }
        ConvertTo-SanteSection -Id 'network' -Title 'Réseau' -Status $status -Score $score -Summary ([string]$cartes.Count + ' adaptateur(s), lien ' + $(if ($lien) { 'actif' } else { 'inactif' }) + '.') -Recommendations (Get-SanteListeTexte -Valeurs $recs) -Metrics $metrics -Tables @($table) -Findings $faits -Raw (Get-SanteTexteCourt -Texte $wifiTexte -Max 2000) -Source $source
    }
}

function Get-SanteSectionSecurite {
    [CmdletBinding()]
    param()
    $source = 'Get-MpComputerStatus, Get-MpThreatDetection, Get-NetFirewallProfile, Get-BitLockerVolume, Confirm-SecureBootUEFI, Get-Tpm, UAC, Get-SmbServerConfiguration'
    Invoke-SanteGarde -Id 'security' -Title 'Sécurité' -Source $source -Corps {
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai -Valeur 20000) -Action {
            $rtp = $null
            $age = $null
            $moteur = ''
            $signatures = ''
            $menaces = 0
            $parefeu = 0
            $parefeuOff = 0
            $bitlocker = ''
            $tpmPresent = $null
            $tpmPret = $null
            $lua = $null
            $consent = $null
            $smb = $null
            try {
                $mp = Get-MpComputerStatus -ErrorAction Stop
                if ($mp) {
                    if ($null -ne $mp.RealTimeProtectionEnabled) { $rtp = [bool]$mp.RealTimeProtectionEnabled }
                    $moteur = [string]$mp.AMEngineVersion
                    $signatures = [string]$mp.AntivirusSignatureVersion
                    if ($mp.AntivirusSignatureLastUpdated) {
                        $age = ((Get-Date) - [datetime]$mp.AntivirusSignatureLastUpdated).TotalDays
                    }
                }
            }
            catch { $null = $_.Exception.Message }
            try {
                foreach ($menace in @(Get-MpThreatDetection -ErrorAction Stop)) {
                    if ($null -eq $menace) { continue }
                    $menaces++
                    if ($menaces -ge 30) { break }
                }
            }
            catch { $null = $_.Exception.Message }
            try {
                foreach ($profil in @(Get-NetFirewallProfile -ErrorAction Stop)) {
                    if ($null -eq $profil) { continue }
                    $parefeu++
                    $actif = $true
                    if ($null -ne $profil.Enabled) { $actif = [bool]$profil.Enabled }
                    if (-not $actif) { $parefeuOff++ }
                }
            }
            catch { $null = $_.Exception.Message }
            try {
                foreach ($vol in @(Get-BitLockerVolume -ErrorAction Stop)) {
                    if ($null -eq $vol) { continue }
                    $point = [string]$vol.MountPoint
                    if ($point -match '(?i)^C:') {
                        $bitlocker = [string]$vol.ProtectionStatus
                    }
                    if (-not $bitlocker) { $bitlocker = [string]$vol.ProtectionStatus }
                }
            }
            catch { $null = $_.Exception.Message }
            try {
                $tpm = Get-Tpm -ErrorAction Stop
                if ($tpm) {
                    $tpmPresent = [bool]$tpm.TpmPresent
                    $tpmPret = [bool]$tpm.TpmReady
                }
            }
            catch { $null = $_.Exception.Message }
            try {
                $uac = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction Stop
                if ($uac) {
                    if ($null -ne $uac.EnableLUA) { $lua = [int]$uac.EnableLUA }
                    if ($null -ne $uac.ConsentPromptBehaviorAdmin) { $consent = [int]$uac.ConsentPromptBehaviorAdmin }
                }
            }
            catch { $null = $_.Exception.Message }
            try {
                $smbConf = Get-SmbServerConfiguration -ErrorAction Stop
                if ($smbConf -and $null -ne $smbConf.EnableSMB1Protocol) { $smb = [bool]$smbConf.EnableSMB1Protocol }
            }
            catch { $null = $_.Exception.Message }
            [pscustomobject]@{
                Rtp = $rtp; Age = $age; Moteur = $moteur; Signatures = $signatures; Menaces = $menaces
                Parefeu = $parefeu; ParefeuOff = $parefeuOff; BitLocker = $bitlocker
                TpmPresent = $tpmPresent; TpmPret = $tpmPret; Lua = $lua; Consent = $consent; Smb = $smb
            }
        }
        if ($null -eq $data) { $data = [pscustomobject]@{} }
        $secure = $null
        try { $secure = Confirm-SecureBootUEFI -ErrorAction Stop } catch { $secure = $null }
        $defender = Get-SanteStatutDefender -TempsReel $data.Rtp -AgeJours $data.Age
        $feu = Get-SanteStatutPareFeu -Profils ([int]$data.Parefeu) -Desactives ([int]$data.ParefeuOff)
        $bit = Get-SanteStatutBitLocker -Protection ([string]$data.BitLocker)
        $sb = Get-SanteStatutSecureBoot -Actif $secure
        $tpm = Get-SanteStatutTpm -Present $data.TpmPresent -Pret $data.TpmPret
        $uac = Get-SanteStatutUac -EnableLua $data.Lua -Consentement $data.Consent
        $smbVerdict = Get-SanteStatutSmb -Active $data.Smb
        $menaceStatut = 'ok'
        if ([int]$data.Menaces -gt 0) { $menaceStatut = 'warning' }
        $etats = @($defender.Status, $feu.Status, $bit.Status, $sb.Status, $tpm.Status, $uac.Status, $smbVerdict.Status, $menaceStatut)
        $status = Get-SantePireStatut -Statuts $etats
        $score = Get-SanteScorePlancher -Scores @($defender.Score, $feu.Score, $bit.Score, $sb.Score, $tpm.Score, $uac.Score, $smbVerdict.Score)
        $recs = New-Object System.Collections.Generic.List[string]
        foreach ($verdict in @($defender, $feu, $bit, $sb, $tpm, $uac, $smbVerdict)) {
            if ($verdict.Recommandation) { [void]$recs.Add([string]$verdict.Recommandation) }
        }
        if ([int]$data.Menaces -gt 0) { [void]$recs.Add('Examiner les détections Microsoft Defender récentes.') }
        $faits = New-Object System.Collections.Generic.List[object]
        foreach ($verdict in @($defender, $feu, $bit, $sb, $tpm, $uac, $smbVerdict)) {
            $constat = ConvertTo-SanteConstatSeuil -Verdict $verdict -Evidence 'sécurité'
            if ($constat) { [void]$faits.Add($constat) }
        }
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'Defender temps réel' -Value $(if ($null -eq $data.Rtp) { 'n/d' } elseif ($data.Rtp) { 'actif' } else { 'inactif' }) -Status $defender.Status),
            (ConvertTo-SanteMetrique -Label 'Signatures' -Value ([string]$data.Signatures) -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Détections récentes' -Value ([string]$data.Menaces) -Status $menaceStatut),
            (ConvertTo-SanteMetrique -Label 'Pare-feu' -Value (([string]$data.ParefeuOff) + ' profil(s) inactif(s)') -Status $feu.Status),
            (ConvertTo-SanteMetrique -Label 'BitLocker' -Value $(if ($data.BitLocker) { [string]$data.BitLocker } else { 'n/d' }) -Status $bit.Status),
            (ConvertTo-SanteMetrique -Label 'Secure Boot' -Value $(if ($null -eq $secure) { 'n/d' } elseif ($secure) { 'actif' } else { 'inactif' }) -Status $sb.Status),
            (ConvertTo-SanteMetrique -Label 'TPM' -Value $(if ($null -eq $data.TpmPresent) { 'n/d' } elseif ($data.TpmPresent -and $data.TpmPret) { 'prêt' } elseif ($data.TpmPresent) { 'présent' } else { 'absent' }) -Status $tpm.Status),
            (ConvertTo-SanteMetrique -Label 'UAC' -Value $(if ($null -eq $data.Lua) { 'n/d' } elseif ([int]$data.Lua -eq 0) { 'désactivé' } else { 'actif' }) -Status $uac.Status),
            (ConvertTo-SanteMetrique -Label 'SMBv1' -Value $(if ($null -eq $data.Smb) { 'n/d' } elseif ($data.Smb) { 'activé' } else { 'désactivé' }) -Status $smbVerdict.Status)
        )
        ConvertTo-SanteSection -Id 'security' -Title 'Sécurité' -Status $status -Score $score -Summary 'Synthèse Defender, pare-feu, BitLocker, Secure Boot, TPM, UAC et SMBv1.' -Recommendations (Get-SanteListeTexte -Valeurs $recs.ToArray()) -Metrics $metrics -Findings $faits.ToArray() -Source $source
    }
}

function Get-SanteSectionFirmware {
    [CmdletBinding()]
    param()
    $source = 'Get-CimInstance Win32_BIOS, Get-ComputerInfo, Confirm-SecureBootUEFI'
    Invoke-SanteGarde -Id 'bios-firmware' -Title 'BIOS et firmware' -Source $source -Corps {
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai) -Action {
            $fabricant = ''
            $version = ''
            $date = ''
            $mode = ''
            try {
                foreach ($bios in @(Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop)) {
                    if ($null -eq $bios) { continue }
                    if ($bios.Manufacturer) { $fabricant = [string]$bios.Manufacturer }
                    if ($bios.SMBIOSBIOSVersion) { $version = [string]$bios.SMBIOSBIOSVersion }
                    if ($bios.ReleaseDate) {
                        try { $date = ([datetime]$bios.ReleaseDate).ToString('yyyy-MM-dd') } catch { $date = '' }
                    }
                }
            }
            catch { $null = $_.Exception.Message }
            try {
                $info = Get-ComputerInfo -ErrorAction Stop
                if ($info) {
                    if (-not $version -and $info.BiosSMBIOSBIOSVersion) { $version = [string]$info.BiosSMBIOSBIOSVersion }
                    if ($info.BiosFirmwareType) { $mode = [string]$info.BiosFirmwareType }
                    if (-not $date -and $info.BiosReleaseDate) {
                        try { $date = ([datetime]$info.BiosReleaseDate).ToString('yyyy-MM-dd') } catch { $date = '' }
                    }
                }
            }
            catch { $null = $_.Exception.Message }
            [pscustomobject]@{ Fabricant = $fabricant; Version = $version; Date = $date; Mode = $mode }
        }
        if ($null -eq $data -or (-not $data.Version -and -not $data.Fabricant)) {
            return (ConvertTo-SanteSectionRatee -Id 'bios-firmware' -Title 'BIOS et firmware' -Source $source -Message 'BIOS illisible.')
        }
        $age = $null
        if ($data.Date) {
            try { $age = ((Get-Date) - [datetime]$data.Date).TotalDays } catch { $age = $null }
        }
        $ageVerdict = Get-SanteStatutFirmwareAge -AgeJours $age
        $uefi = $false
        $mode = [string]$data.Mode
        if ($mode -match '(?i)Uefi|UEFI') { $uefi = $true }
        $secure = $null
        try { $secure = Confirm-SecureBootUEFI -ErrorAction Stop } catch { $secure = $null }
        if ($null -ne $secure) { $uefi = $true }
        $modeStatut = 'ok'
        $modeTxt = 'UEFI'
        if (-not $uefi) {
            if (-not $mode) { $modeTxt = 'inconnu'; $modeStatut = 'info' }
            else { $modeTxt = 'BIOS hérité'; $modeStatut = 'warning' }
        }
        $status = Get-SantePireStatut -Statuts @($ageVerdict.Status, $modeStatut)
        $score = $ageVerdict.Score
        if ($modeStatut -eq 'warning' -and ($null -eq $score -or $score -gt 50)) { $score = 50 }
        if ($status -eq 'ok' -and $null -eq $score) { $score = 100 }
        $recs = @()
        if ($ageVerdict.Recommandation) { $recs += [string]$ageVerdict.Recommandation }
        if ($modeStatut -eq 'warning') { $recs += 'Le PC démarre en mode BIOS hérité : passer en UEFI si le matériel le permet.' }
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'Fabricant' -Value ([string]$data.Fabricant) -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Version' -Value ([string]$data.Version) -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Date' -Value $(if ($data.Date) { [string]$data.Date } else { 'inconnue' }) -Status $ageVerdict.Status),
            (ConvertTo-SanteMetrique -Label 'Mode' -Value $modeTxt -Status $modeStatut)
        )
        $faits = @()
        $constat = ConvertTo-SanteConstatSeuil -Verdict $ageVerdict -Evidence 'Win32_BIOS.ReleaseDate'
        if ($constat) { $faits = @($constat) }
        ConvertTo-SanteSection -Id 'bios-firmware' -Title 'BIOS et firmware' -Status $status -Score $score -Summary ('BIOS ' + [string]$data.Version + ', mode ' + $modeTxt + '.') -Recommendations $recs -Metrics $metrics -Findings $faits -Source $source
    }
}

function Get-SanteSectionPilote {
    [CmdletBinding()]
    param()
    $source = 'Get-PnpDevice, Win32_PnPEntity ConfigManagerErrorCode'
    Invoke-SanteGarde -Id 'drivers' -Title 'Pilotes et périphériques' -Source $source -Corps {
        $appareils = @()
        try { $appareils = @(Get-SanteInventairePnp) } catch { $appareils = @() }
        if ($appareils.Count -eq 0) {
            return (ConvertTo-SanteSectionRatee -Id 'drivers' -Title 'Pilotes et périphériques' -Source $source -Message 'Inventaire des périphériques illisible.')
        }
        $lignes = New-Object System.Collections.Generic.List[object]
        $erreurs = 0
        $attentions = 0
        foreach ($appareil in $appareils) {
            if ($null -eq $appareil) { continue }
            $statut = [string]$appareil.Statut
            $enErreur = $statut -eq 'Error' -or $statut -eq 'Unknown' -or $statut -eq 'UNKNOWN' -or [int]$appareil.Code -ne 0
            if (-not $enErreur) { continue }
            $gravite = 'warning'
            if (@(10, 28, 31, 39, 43) -contains [int]$appareil.Code) { $gravite = 'critical'; $erreurs++ }
            else { $attentions++ }
            if ($lignes.Count -lt 40) {
                [void]$lignes.Add(@([string]$appareil.Nom, [string]$appareil.Code, $statut, $gravite))
            }
        }
        $status = 'ok'
        $score = 100
        $recs = @()
        if ($erreurs -gt 0) {
            $status = 'critical'
            $score = 25
            $recs = @('Réinstaller ou mettre à jour le pilote des périphériques en erreur (codes 10, 28, 31, 39 ou 43).')
        }
        elseif ($attentions -gt 0) {
            $status = 'warning'
            $score = 55
            $recs = @('Examiner les périphériques en avertissement ou au statut inconnu.')
        }
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'Périphériques lus' -Value ([string]$appareils.Count) -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Erreurs graves' -Value ([string]$erreurs) -Status $(if ($erreurs -gt 0) { 'critical' } else { 'ok' })),
            (ConvertTo-SanteMetrique -Label 'Avertissements' -Value ([string]$attentions) -Status $(if ($attentions -gt 0) { 'warning' } else { 'ok' }))
        )
        $table = ConvertTo-SanteTableau -Title 'Périphériques en défaut' -Columns @('Nom', 'Code', 'Statut', 'Gravité') -Rows $lignes.ToArray()
        $resume = 'Aucun périphérique en erreur.'
        if ($erreurs -gt 0 -or $attentions -gt 0) {
            $resume = [string]$erreurs + ' erreur(s) grave(s), ' + [string]$attentions + ' avertissement(s).'
        }
        ConvertTo-SanteSection -Id 'drivers' -Title 'Pilotes et périphériques' -Status $status -Score $score -Summary $resume -Recommendations $recs -Metrics $metrics -Tables @($table) -Source $source
    }
}

function Test-SanteRedemarrageEtendu {
    [CmdletBinding()]
    param()
    if (Test-SanteCleRedemarrage) { return $true }
    $autres = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    )
    foreach ($cle in $autres) {
        if (Test-Path -LiteralPath $cle -ErrorAction SilentlyContinue) { return $true }
    }
    $false
}

function Get-SanteSectionMiseAJour {
    [CmdletBinding()]
    param()
    $source = 'Get-HotFix, registre RebootPending, service wuauserv'
    Invoke-SanteGarde -Id 'windows-update' -Title 'Mises à jour Windows' -Source $source -Corps {
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai) -Action {
            $maj = New-Object System.Collections.Generic.List[object]
            try {
                foreach ($kb in @(Get-HotFix -ErrorAction Stop)) {
                    if ($null -eq $kb) { continue }
                    $date = ''
                    if ($kb.InstalledOn) {
                        try { $date = ([datetime]$kb.InstalledOn).ToString('yyyy-MM-dd') } catch { $date = [string]$kb.InstalledOn }
                    }
                    [void]$maj.Add([pscustomobject]@{
                            Id   = [string]$kb.HotFixID
                            Desc = [string]$kb.Description
                            Date = $date
                        })
                }
            }
            catch { $null = $_.Exception.Message }
            $service = ''
            $demarrage = ''
            try {
                $svc = Get-Service -Name 'wuauserv' -ErrorAction Stop
                if ($svc) {
                    $service = [string]$svc.Status
                    $demarrage = [string]$svc.StartType
                }
            }
            catch { $null = $_.Exception.Message }
            [pscustomobject]@{ Maj = $maj.ToArray(); Service = $service; Demarrage = $demarrage }
        }
        $maj = @()
        $service = ''
        $demarrage = ''
        if ($data) {
            $maj = @($data.Maj | Where-Object { $null -ne $_ })
            $service = [string]$data.Service
            $demarrage = [string]$data.Demarrage
        }
        $plusRecente = $null
        foreach ($kb in $maj) {
            if (-not $kb.Date) { continue }
            try {
                $date = [datetime]$kb.Date
                if ($null -eq $plusRecente -or $date -gt $plusRecente) { $plusRecente = $date }
            }
            catch { $null = $_.Exception.Message }
        }
        $age = $null
        if ($null -ne $plusRecente) { $age = ((Get-Date) - $plusRecente).TotalDays }
        $reboot = $false
        try { $reboot = [bool](Test-SanteRedemarrageEtendu) } catch { $reboot = $false }
        $arrete = ($demarrage -eq 'Automatic' -and $service -and $service -ne 'Running')
        $verdict = Get-SanteStatutMaj -AgeJours $age -Redemarrage:$reboot -ServiceArrete:$arrete
        $lignes = New-Object System.Collections.Generic.List[object]
        $triees = @($maj | Sort-Object { $_.Date } -Descending)
        $n = 0
        foreach ($kb in $triees) {
            if ($n -ge 15) { break }
            [void]$lignes.Add(@([string]$kb.Id, [string]$kb.Desc, [string]$kb.Date))
            $n++
        }
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'Dernière mise à jour' -Value $(if ($plusRecente) { $plusRecente.ToString('yyyy-MM-dd') } else { 'inconnue' }) -Status $verdict.Status),
            (ConvertTo-SanteMetrique -Label 'Correctifs lus' -Value ([string]$maj.Count) -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Redémarrage' -Value $(if ($reboot) { 'en attente' } else { 'non' }) -Status $(if ($reboot) { 'warning' } else { 'ok' })),
            (ConvertTo-SanteMetrique -Label 'wuauserv' -Value ($service + ' / ' + $demarrage) -Status $(if ($arrete) { 'warning' } else { 'info' }))
        )
        $table = ConvertTo-SanteTableau -Title 'Correctifs récents' -Columns @('Correctif', 'Description', 'Date') -Rows $lignes.ToArray()
        $recs = @()
        if ($verdict.Recommandation) { $recs = @([string]$verdict.Recommandation) }
        $faits = @()
        $constat = ConvertTo-SanteConstatSeuil -Verdict $verdict -Evidence 'Windows Update'
        if ($constat) { $faits = @($constat) }
        $resume = 'Dernière mise à jour inconnue.'
        if ($plusRecente) { $resume = 'Dernière mise à jour le ' + $plusRecente.ToString('yyyy-MM-dd') + '.' }
        ConvertTo-SanteSection -Id 'windows-update' -Title 'Mises à jour Windows' -Status $verdict.Status -Score $verdict.Score -Summary $resume -Recommendations $recs -Metrics $metrics -Tables @($table) -Findings $faits -Source $source
    }
}

function Get-SanteSectionJournal {
    [CmdletBinding()]
    param()
    $source = 'Get-WinEvent System et Application (30 jours), Kernel-Power 41, Disk 7/51/153, Ntfs 55'
    Invoke-SanteGarde -Id 'event-logs' -Title 'Journaux' -Source $source -Corps {
        $evenements = New-Object System.Collections.Generic.List[object]
        foreach ($journal in @('System', 'Application')) {
            try {
                foreach ($evt in @(Get-SanteEvenementBrut -Journal $journal -Niveau @(1, 2) -Jours 30 -Max 80)) {
                    if ($null -ne $evt) { [void]$evenements.Add($evt) }
                }
            }
            catch { $null = $_.Exception.Message }
        }
        $kp = @()
        $disk = @()
        $ntfs = @()
        try { $kp = @(Get-SanteEvenementBrut -Journal 'System' -Fournisseur 'Microsoft-Windows-Kernel-Power' -Identifiant @(41) -Jours 30 -Max 20) } catch { $kp = @() }
        try { $disk = @(Get-SanteEvenementBrut -Journal 'System' -Fournisseur 'disk' -Identifiant @(7, 51, 153) -Jours 30 -Max 20) } catch { $disk = @() }
        try { $ntfs = @(Get-SanteEvenementBrut -Journal 'System' -Fournisseur 'Ntfs' -Identifiant @(55) -Jours 30 -Max 20) } catch { $ntfs = @() }
        $critique = 0
        $erreurs = 0
        $groupes = @{}
        foreach ($evt in $evenements) {
            if ([int]$evt.Level -eq 1) { $critique++ } else { $erreurs++ }
            $cle = [string]$evt.Provider
            if (-not $cle) { $cle = 'inconnu' }
            if (-not $groupes.ContainsKey($cle)) { $groupes[$cle] = 0 }
            $groupes[$cle] = [int]$groupes[$cle] + 1
        }
        $verdict = Get-SanteStatutJournal -Critique $critique -Erreurs $erreurs -KernelPower41 @($kp).Count -DiskFaults @($disk).Count -Ntfs55 @($ntfs).Count
        $lignes = New-Object System.Collections.Generic.List[object]
        $n = 0
        foreach ($cle in @($groupes.Keys | Sort-Object { $groupes[$_] } -Descending)) {
            if ($n -ge 20) { break }
            [void]$lignes.Add(@($cle, [string]$groupes[$cle]))
            $n++
        }
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'Critiques 30 j' -Value ([string]$critique) -Status $(if ($critique -gt 0) { 'critical' } else { 'ok' })),
            (ConvertTo-SanteMetrique -Label 'Erreurs 30 j' -Value ([string]$erreurs) -Status $(if ($erreurs -gt 50) { 'critical' } elseif ($erreurs -gt 10) { 'warning' } else { 'ok' })),
            (ConvertTo-SanteMetrique -Label 'Kernel-Power 41' -Value ([string]@($kp).Count) -Status $(if (@($kp).Count -ge 2) { 'critical' } elseif (@($kp).Count -eq 1) { 'warning' } else { 'ok' })),
            (ConvertTo-SanteMetrique -Label 'Disque 7/51/153' -Value ([string]@($disk).Count) -Status $(if (@($disk).Count -gt 0) { 'critical' } else { 'ok' })),
            (ConvertTo-SanteMetrique -Label 'NTFS 55' -Value ([string]@($ntfs).Count) -Status $(if (@($ntfs).Count -gt 3) { 'critical' } elseif (@($ntfs).Count -gt 0) { 'warning' } else { 'ok' }))
        )
        $table = ConvertTo-SanteTableau -Title 'Erreurs par source' -Columns @('Source', 'Nombre') -Rows $lignes.ToArray()
        $recs = @()
        if ($verdict.Recommandation) { $recs = @([string]$verdict.Recommandation) }
        $faits = @()
        $constat = ConvertTo-SanteConstatSeuil -Verdict $verdict -Evidence 'journaux 30 jours'
        if ($constat) { $faits = @($constat) }
        ConvertTo-SanteSection -Id 'event-logs' -Title 'Journaux' -Status $verdict.Status -Score $verdict.Score -Summary ('Critiques : ' + [string]$critique + ', erreurs : ' + [string]$erreurs + ' sur 30 jours.') -Recommendations $recs -Metrics $metrics -Tables @($table) -Findings $faits -Source $source
    }
}

function Get-SanteSectionEcranBleu {
    [CmdletBinding()]
    param()
    $source = 'BugCheck 1001, Minidump'
    Invoke-SanteGarde -Id 'bsod' -Title 'Écrans bleus' -Source $source -Corps {
        $bug = @()
        try { $bug = @(Get-SanteEvenementBrut -Journal 'System' -Fournisseur 'Microsoft-Windows-WER-SystemErrorReporting' -Identifiant @(1001) -Jours 30 -Max 20) } catch { $bug = @() }
        $dumps = 0
        try {
            $dossier = 'C:\Windows\Minidump'
            if (Test-Path -LiteralPath $dossier -ErrorAction SilentlyContinue) {
                $seuil = (Get-Date).AddDays(-30)
                foreach ($fichier in @(Get-ChildItem -LiteralPath $dossier -Filter '*.dmp' -ErrorAction SilentlyContinue)) {
                    if ($null -eq $fichier) { continue }
                    if ($fichier.LastWriteTime -ge $seuil) { $dumps++ }
                }
            }
        }
        catch { $null = $_.Exception.Message }
        $memoire = $false
        $codes = New-Object System.Collections.Generic.List[string]
        foreach ($evt in $bug) {
            if ($null -eq $evt) { continue }
            if (Test-SanteCodeMemoire -Texte ([string]$evt.Message)) { $memoire = $true }
            $extrait = Get-SanteTexteCourt -Texte ([string]$evt.Message) -Max 120
            if ($codes.Count -lt 5 -and $extrait) { [void]$codes.Add($extrait) }
        }
        $n = @($bug).Count
        $status = 'ok'
        $score = 100
        $recs = @()
        if ($n -gt 0 -or $dumps -gt 0) {
            $status = 'critical'
            $score = 20
            $recs = @("Analyser l'écran bleu récent avant de réutiliser le PC en production.")
            if ($memoire) { $recs += 'Le code est lié à la mémoire : lancer un diagnostic mémoire.' }
        }
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'BugCheck 1001' -Value ([string]$n) -Status $(if ($n -gt 0) { 'critical' } else { 'ok' })),
            (ConvertTo-SanteMetrique -Label 'Minidumps 30 j' -Value ([string]$dumps) -Status $(if ($dumps -gt 0) { 'critical' } else { 'ok' })),
            (ConvertTo-SanteMetrique -Label 'Code mémoire' -Value $(if ($memoire) { 'oui' } else { 'non' }) -Status $(if ($memoire) { 'critical' } else { 'ok' }))
        )
        $resume = 'Aucun écran bleu ni minidump sur 30 jours.'
        if ($status -ne 'ok') { $resume = [string]$n + ' BugCheck, ' + [string]$dumps + ' minidump(s).' }
        ConvertTo-SanteSection -Id 'bsod' -Title 'Écrans bleus' -Status $status -Score $score -Summary $resume -Recommendations $recs -Metrics $metrics -Raw (Get-SanteTexteCourt -Texte ($codes -join ' | ') -Max 1500) -Source $source
    }
}

function Get-SanteSectionWhea {
    [CmdletBinding()]
    param()
    $source = 'Microsoft-Windows-WHEA-Logger, événements 17, 18, 19 et 47'
    Invoke-SanteGarde -Id 'whea' -Title 'Erreurs matérielles WHEA' -Source $source -Corps {
        $evenements = @()
        try { $evenements = @(Get-SanteEvenementBrut -Journal 'System' -Fournisseur 'Microsoft-Windows-WHEA-Logger' -Jours 30 -Max 40) } catch { $evenements = @() }
        $cibles = 0
        $nonCorrige = $false
        $lignes = New-Object System.Collections.Generic.List[object]
        foreach ($evt in $evenements) {
            if ($null -eq $evt) { continue }
            $id = [int]$evt.Id
            if (@(17, 18, 19, 47) -contains $id) { $cibles++ }
            $texte = [string]$evt.Message
            if ($id -eq 18 -or $texte -match '(?i)uncorrected|not corrected|non[ -]corrig|\bfatal\b' -or [int]$evt.Level -eq 1) { $nonCorrige = $true }
            if ($lignes.Count -lt 12) {
                [void]$lignes.Add(@([string]$id, [string]$evt.Level, (Get-SanteTexteCourt -Texte $texte -Max 160)))
            }
        }
        $status = 'ok'
        $score = 100
        $recs = @()
        if ($evenements.Count -eq 0) {
            $status = 'ok'
        }
        elseif ($nonCorrige) {
            $status = 'critical'
            $score = 15
            $recs = @('Erreur matérielle WHEA non corrigée : contrôler la RAM, le disque et les températures.')
        }
        else {
            $status = 'warning'
            $score = 50
            $recs = @('Des erreurs matérielles corrigées sont enregistrées : surveiller la stabilité.')
        }
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'Événements 30 j' -Value ([string]$evenements.Count) -Status $status),
            (ConvertTo-SanteMetrique -Label '17/18/19/47' -Value ([string]$cibles) -Status $(if ($nonCorrige) { 'critical' } elseif ($cibles -gt 0) { 'warning' } else { 'ok' }))
        )
        $table = ConvertTo-SanteTableau -Title 'WHEA' -Columns @('Id', 'Niveau', 'Extrait') -Rows $lignes.ToArray()
        $resume = 'Aucun événement WHEA sur 30 jours.'
        if ($evenements.Count -gt 0) { $resume = [string]$evenements.Count + ' événement(s) WHEA sur 30 jours.' }
        ConvertTo-SanteSection -Id 'whea' -Title 'Erreurs matérielles WHEA' -Status $status -Score $score -Summary $resume -Recommendations $recs -Metrics $metrics -Tables @($table) -Source $source
    }
}

function Get-SanteSectionFiabilite {
    [CmdletBinding()]
    param()
    $source = 'Win32_ReliabilityStabilityMetrics, Win32_ReliabilityRecords'
    Invoke-SanteGarde -Id 'reliability' -Title 'Fiabilité' -Source $source -Corps {
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai) -Action {
            $indice = $null
            $date = ''
            try {
                $recente = $null
                foreach ($mesure in @(Get-CimInstance -ClassName Win32_ReliabilityStabilityMetrics -ErrorAction Stop)) {
                    if ($null -eq $mesure) { continue }
                    if ($null -eq $recente) { $recente = $mesure; continue }
                    try {
                        if ([datetime]$mesure.TimeGenerated -gt [datetime]$recente.TimeGenerated) { $recente = $mesure }
                    }
                    catch { $null = $_.Exception.Message }
                }
                if ($recente -and $null -ne $recente.SystemStabilityIndex) {
                    $indice = [double]$recente.SystemStabilityIndex
                    try { $date = ([datetime]$recente.TimeGenerated).ToString('yyyy-MM-dd') } catch { $date = '' }
                }
            }
            catch { $null = $_.Exception.Message }
            $records = New-Object System.Collections.Generic.List[object]
            try {
                $seuil = (Get-Date).AddDays(-30)
                foreach ($record in @(Get-CimInstance -ClassName Win32_ReliabilityRecords -ErrorAction Stop)) {
                    if ($null -eq $record) { continue }
                    $compter = $true
                    if ($record.TimeGenerated) {
                        try { if ([datetime]$record.TimeGenerated -lt $seuil) { $compter = $false } } catch { $compter = $true }
                    }
                    if (-not $compter) { continue }
                    if ($records.Count -ge 15) { break }
                    $quand = ''
                    try { $quand = ([datetime]$record.TimeGenerated).ToString('yyyy-MM-dd') } catch { $quand = '' }
                    [void]$records.Add([pscustomobject]@{
                            Quand   = $quand
                            Source  = [string]$record.SourceName
                            Produit = [string]$record.ProductName
                            Id      = [string]$record.EventIdentifier
                        })
                }
            }
            catch { $null = $_.Exception.Message }
            [pscustomobject]@{ Indice = $indice; Date = $date; Records = $records.ToArray() }
        }
        $indice = $null
        $records = @()
        $date = ''
        if ($data) {
            $indice = $data.Indice
            $date = [string]$data.Date
            $records = @($data.Records | Where-Object { $null -ne $_ })
        }
        $verdict = Get-SanteStatutFiabilite -Indice $indice
        $lignes = New-Object System.Collections.Generic.List[object]
        foreach ($record in $records) {
            [void]$lignes.Add(@([string]$record.Quand, [string]$record.Source, [string]$record.Produit, [string]$record.Id))
        }
        $recs = @()
        if ($verdict.Recommandation) { $recs = @([string]$verdict.Recommandation) }
        if ($records.Count -gt 8 -and $verdict.Status -eq 'ok') {
            $recs += 'Plusieurs enregistrements de fiabilité sur 30 jours : ouvrir le moniteur de fiabilité.'
        }
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'Indice' -Value $(if ($null -ne $indice) { Format-SanteNombre -Nombre ([double]$indice) } else { 'n/d' }) -Status $verdict.Status),
            (ConvertTo-SanteMetrique -Label 'Date' -Value $(if ($date) { $date } else { 'n/d' }) -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Enregistrements 30 j' -Value ([string]$records.Count) -Status 'info')
        )
        $table = ConvertTo-SanteTableau -Title 'Enregistrements récents' -Columns @('Date', 'Source', 'Produit', 'Id') -Rows $lignes.ToArray()
        $faits = @()
        $constat = ConvertTo-SanteConstatSeuil -Verdict $verdict -Evidence 'SystemStabilityIndex'
        if ($constat) { $faits = @($constat) }
        $resume = 'Indice de fiabilité non lu.'
        if ($null -ne $indice) { $resume = 'Indice ' + (Format-SanteNombre -Nombre ([double]$indice)) + '.' }
        ConvertTo-SanteSection -Id 'reliability' -Title 'Fiabilité' -Status $verdict.Status -Score $verdict.Score -Summary $resume -Recommendations $recs -Metrics $metrics -Tables @($table) -Findings $faits -Source $source
    }
}

function Get-SanteSectionDemarrage {
    [CmdletBinding()]
    param()
    $source = 'Win32_StartupCommand, Get-ScheduledTask, Microsoft-Windows-Diagnostics-Performance 100'
    Invoke-SanteGarde -Id 'startup' -Title 'Démarrage' -Source $source -Corps {
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai) -Action {
            $commandes = New-Object System.Collections.Generic.List[object]
            try {
                foreach ($cmd in @(Get-CimInstance -ClassName Win32_StartupCommand -ErrorAction Stop)) {
                    if ($null -eq $cmd) { continue }
                    if ($commandes.Count -ge 30) { break }
                    [void]$commandes.Add([pscustomobject]@{
                            Nom      = [string]$cmd.Name
                            Commande = [string]$cmd.Command
                            Lieu     = [string]$cmd.Location
                        })
                }
            }
            catch { $null = $_.Exception.Message }
            $taches = New-Object System.Collections.Generic.List[object]
            try {
                foreach ($tache in @(Get-ScheduledTask -ErrorAction Stop)) {
                    if ($null -eq $tache) { continue }
                    $chemin = [string]$tache.TaskPath
                    if ($chemin -like '\Microsoft*') { continue }
                    $etat = [string]$tache.State
                    if ($etat -eq 'Disabled') { continue }
                    if ($taches.Count -ge 40) { break }
                    [void]$taches.Add([pscustomobject]@{ Nom = [string]$tache.TaskName; Chemin = $chemin; Etat = $etat })
                }
            }
            catch { $null = $_.Exception.Message }
            [pscustomobject]@{ Commandes = $commandes.ToArray(); Taches = $taches.ToArray() }
        }
        $secondes = $null
        try {
            $evts = @(Get-SanteEvenementBrut -Journal 'Microsoft-Windows-Diagnostics-Performance/Operational' -Identifiant @(100) -Jours 14 -Max 5)
            foreach ($evt in $evts) {
                if ($null -eq $evt) { continue }
                if ([string]$evt.Message -match '(?i)(\d+)\s*ms') {
                    $ms = [double]$Matches[1]
                    $secondes = $ms / 1000.0
                    break
                }
            }
        }
        catch { $null = $_.Exception.Message }
        $commandes = @()
        $taches = @()
        if ($data) {
            $commandes = @($data.Commandes | Where-Object { $null -ne $_ })
            $taches = @($data.Taches | Where-Object { $null -ne $_ })
        }
        $duree = Get-SanteStatutDemarrage -Secondes $secondes
        $prog = Get-SanteStatutProgrammeDemarrage -Nombre $commandes.Count
        $status = Get-SantePireStatut -Statuts @($duree.Status, $prog.Status)
        $score = Get-SanteScorePlancher -Scores @($duree.Score, $prog.Score)
        $recs = @()
        if ($duree.Recommandation) { $recs += [string]$duree.Recommandation }
        if ($prog.Recommandation) { $recs += [string]$prog.Recommandation }
        $lignes = New-Object System.Collections.Generic.List[object]
        foreach ($cmd in $commandes) {
            $commande = Protect-SanteMessage -Message ([string]$cmd.Commande)
            [void]$lignes.Add(@([string]$cmd.Nom, (Get-SanteTexteCourt -Texte $commande -Max 120), [string]$cmd.Lieu))
        }
        $lignesT = New-Object System.Collections.Generic.List[object]
        foreach ($tache in $taches) {
            if ($lignesT.Count -ge 20) { break }
            [void]$lignesT.Add(@([string]$tache.Nom, [string]$tache.Chemin, [string]$tache.Etat))
        }
        $dureeTxt = 'n/d'
        if ($null -ne $secondes) { $dureeTxt = (Format-SanteNombre -Nombre ([double]$secondes)) + ' s' }
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'Durée de boot' -Value $dureeTxt -Status $duree.Status),
            (ConvertTo-SanteMetrique -Label 'Programmes' -Value ([string]$commandes.Count) -Status $prog.Status),
            (ConvertTo-SanteMetrique -Label 'Tâches hors Microsoft' -Value ([string]$taches.Count) -Status 'info')
        )
        $tables = @(
            (ConvertTo-SanteTableau -Title 'Programmes de démarrage' -Columns @('Nom', 'Commande', 'Lieu') -Rows $lignes.ToArray()),
            (ConvertTo-SanteTableau -Title 'Tâches planifiées hors Microsoft' -Columns @('Nom', 'Chemin', 'État') -Rows $lignesT.ToArray())
        )
        ConvertTo-SanteSection -Id 'startup' -Title 'Démarrage' -Status $status -Score $score -Summary ([string]$commandes.Count + ' programme(s) au démarrage, boot ' + $dureeTxt + '.') -Recommendations $recs -Metrics $metrics -Tables $tables -Source $source
    }
}

function Get-SanteSectionService {
    [CmdletBinding()]
    param()
    $source = 'Get-Service, Win32_Service DelayedAutoStart'
    Invoke-SanteGarde -Id 'services' -Title 'Services' -Source $source -Corps {
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai) -Action {
            $retard = @{}
            try {
                foreach ($service in @(Get-CimInstance -ClassName Win32_Service -ErrorAction Stop)) {
                    if ($null -eq $service) { continue }
                    if ($service.DelayedAutoStart) { $retard[[string]$service.Name] = $true }
                }
            }
            catch { $null = $_.Exception.Message }
            $arretes = New-Object System.Collections.Generic.List[object]
            foreach ($service in @(Get-Service -ErrorAction Stop)) {
                if ($null -eq $service) { continue }
                if ([string]$service.StartType -ne 'Automatic') { continue }
                if ($retard.ContainsKey([string]$service.Name)) { continue }
                if ([string]$service.Status -eq 'Running') { continue }
                [void]$arretes.Add([pscustomobject]@{ Nom = [string]$service.Name; Etat = [string]$service.Status })
            }
            [pscustomobject]@{ Arretes = $arretes.ToArray() }
        }
        $arretes = @()
        if ($data) { $arretes = @($data.Arretes | Where-Object { $null -ne $_ }) }
        $verdict = Get-SanteStatutServiceArrete -Nombre $arretes.Count
        $lignes = New-Object System.Collections.Generic.List[object]
        foreach ($service in $arretes) {
            if ($lignes.Count -ge 25) { break }
            [void]$lignes.Add(@([string]$service.Nom, [string]$service.Etat))
        }
        $table = ConvertTo-SanteTableau -Title 'Automatiques arrêtés' -Columns @('Service', 'État') -Rows $lignes.ToArray()
        $recs = @()
        if ($verdict.Recommandation) { $recs = @([string]$verdict.Recommandation) }
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'Automatiques arrêtés' -Value ([string]$arretes.Count) -Status $verdict.Status)
        )
        $resume = 'Aucun service en démarrage Automatique arrêté.'
        if ($arretes.Count -gt 0) { $resume = [string]$arretes.Count + ' service(s) Automatique arrêté(s). Les démarrages différés sont ignorés.' }
        ConvertTo-SanteSection -Id 'services' -Title 'Services' -Status $verdict.Status -Score $verdict.Score -Summary $resume -Recommendations $recs -Metrics $metrics -Tables @($table) -Source $source
    }
}

function Get-SanteSectionLogiciel {
    [CmdletBinding()]
    param()
    $source = 'Registre Uninstall 64 bits et 32 bits'
    Invoke-SanteGarde -Id 'software' -Title 'Logiciels installés' -Source $source -Corps {
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai) -Action {
            $liste = New-Object System.Collections.Generic.List[object]
            $chemins = @(
                'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
                'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
            )
            $vus = @{}
            foreach ($chemin in $chemins) {
                $bits = '64'
                if ($chemin -match 'WOW6432Node') { $bits = '32' }
                try {
                    foreach ($app in @(Get-ItemProperty -Path $chemin -ErrorAction Stop)) {
                        if ($null -eq $app) { continue }
                        if ($app.SystemComponent -eq 1) { continue }
                        $nom = [string]$app.DisplayName
                        if (-not $nom) { continue }
                        $cle = $nom.ToLower() + '|' + [string]$app.DisplayVersion
                        if ($vus.ContainsKey($cle)) { continue }
                        $vus[$cle] = $true
                        if ($liste.Count -ge 180) { break }
                        [void]$liste.Add([pscustomobject]@{
                                Nom     = $nom
                                Version = [string]$app.DisplayVersion
                                Editeur = [string]$app.Publisher
                                Date    = [string]$app.InstallDate
                                Bits    = $bits
                            })
                    }
                }
                catch { $null = $_.Exception.Message }
            }
            [pscustomobject]@{ Items = $liste.ToArray() }
        }
        $items = @()
        if ($data) { $items = @($data.Items | Where-Object { $null -ne $_ }) }
        $lignes = New-Object System.Collections.Generic.List[object]
        foreach ($app in @($items | Sort-Object Nom)) {
            [void]$lignes.Add(@([string]$app.Nom, [string]$app.Version, [string]$app.Editeur, [string]$app.Date, [string]$app.Bits))
        }
        $table = ConvertTo-SanteTableau -Title 'Logiciels' -Columns @('Nom', 'Version', 'Éditeur', 'Date', 'Bits') -Rows $lignes.ToArray()
        $resume = [string]$items.Count + ' logiciel(s) installé(s) pour la machine.'
        if ($items.Count -ge 180) { $resume = $resume + ' Liste tronquée à 180 entrées.' }
        ConvertTo-SanteSection -Id 'software' -Title 'Logiciels installés' -Status 'info' -Score $null -Summary $resume -Metrics @((ConvertTo-SanteMetrique -Label 'Nombre' -Value ([string]$items.Count) -Status 'info')) -Tables @($table) -Source $source
    }
}

function Get-SanteSectionPerformance {
    [CmdletBinding()]
    param()
    $source = 'Get-Counter, Win32_PerfFormattedData_PerfOS_Processor, Win32_PerfFormattedData_PerfOS_Memory, Win32_PerfFormattedData_PerfDisk_PhysicalDisk'
    Invoke-SanteGarde -Id 'performance' -Title 'Performances' -Source $source -Corps {
        $data = Invoke-SanteBorne -Millisecondes (Get-SanteDelai -Valeur 20000) -Action {
            $charge = $null
            $disque = $null
            $dispo = $null
            $total = $null
            try {
                foreach ($cpu in @(Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -ErrorAction Stop)) {
                    if ($null -eq $cpu) { continue }
                    if ([string]$cpu.Name -eq '_Total' -and $null -ne $cpu.PercentProcessorTime) { $charge = [double]$cpu.PercentProcessorTime }
                }
            }
            catch { $null = $_.Exception.Message }
            try {
                foreach ($mem in @(Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Memory -ErrorAction Stop)) {
                    if ($null -eq $mem) { continue }
                    if ($null -ne $mem.AvailableMBytes) { $dispo = [double]$mem.AvailableMBytes }
                }
            }
            catch { $null = $_.Exception.Message }
            try {
                foreach ($disk in @(Get-CimInstance -ClassName Win32_PerfFormattedData_PerfDisk_PhysicalDisk -ErrorAction Stop)) {
                    if ($null -eq $disk) { continue }
                    if ([string]$disk.Name -eq '_Total' -and $null -ne $disk.PercentDiskTime) { $disque = [double]$disk.PercentDiskTime }
                }
            }
            catch { $null = $_.Exception.Message }
            try {
                $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
                foreach ($item in @($os)) {
                    if ($null -eq $item) { continue }
                    if ($null -ne $item.TotalVisibleMemorySize) { $total = [double]$item.TotalVisibleMemorySize / 1024 }
                }
            }
            catch { $null = $_.Exception.Message }
            if ($null -eq $charge -or $null -eq $dispo -or $null -eq $disque) {
                try {
                    $echantillon = Get-Counter -Counter @('\Processor(_Total)\% Processor Time', '\Memory\Available MBytes', '\PhysicalDisk(_Total)\% Disk Time') -SampleInterval 1 -MaxSamples 1 -ErrorAction Stop
                    foreach ($sample in @($echantillon.CounterSamples)) {
                        if ($null -eq $sample) { continue }
                        $chemin = [string]$sample.Path
                        if ($null -eq $charge -and $chemin -like '*Processor*') { $charge = [double]$sample.CookedValue }
                        if ($null -eq $dispo -and $chemin -like '*Memory*') { $dispo = [double]$sample.CookedValue }
                        if ($null -eq $disque -and $chemin -like '*PhysicalDisk*') { $disque = [double]$sample.CookedValue }
                    }
                }
                catch { $null = $_.Exception.Message }
            }
            [pscustomobject]@{ Charge = $charge; Disque = $disque; Dispo = $dispo; Total = $total }
        }
        $charge = $null
        $disque = $null
        $dispo = $null
        $total = $null
        if ($data) {
            $charge = $data.Charge
            $disque = $data.Disque
            $dispo = $data.Dispo
            $total = $data.Total
        }
        $verdict = Get-SanteStatutPerformance -Charge $charge -Disque $disque -DisponibleMo $dispo -TotalMo $total
        $metrics = @(
            (ConvertTo-SanteMetrique -Label 'CPU' -Value $(if ($null -ne $charge) { (Format-SanteNombre -Nombre ([double]$charge)) + ' %' } else { 'n/d' }) -Status $(if ($null -eq $charge) { 'info' } elseif ([double]$charge -ge 90) { 'warning' } else { 'ok' })),
            (ConvertTo-SanteMetrique -Label 'Disque' -Value $(if ($null -ne $disque) { (Format-SanteNombre -Nombre ([double]$disque)) + ' %' } else { 'n/d' }) -Status 'info'),
            (ConvertTo-SanteMetrique -Label 'Mémoire disponible' -Value $(if ($null -ne $dispo) { (Format-SanteNombre -Nombre ([double]$dispo)) + ' Mo' } else { 'n/d' }) -Status 'info')
        )
        $recs = @()
        if ($verdict.Recommandation) { $recs = @([string]$verdict.Recommandation) }
        $faits = @()
        $constat = ConvertTo-SanteConstatSeuil -Verdict $verdict -Evidence 'instantané'
        if ($constat) { $faits = @($constat) }
        $resume = 'Instantané des compteurs processeur, disque et mémoire disponible.'
        ConvertTo-SanteSection -Id 'performance' -Title 'Performances' -Status $verdict.Status -Score $verdict.Score -Summary $resume -Recommendations $recs -Metrics $metrics -Findings $faits -Source $source
    }
}

function Get-SanteSectionIntegrite {
    [CmdletBinding()]
    param()
    $source = 'DISM /Online /Cleanup-Image /CheckHealth'
    Invoke-SanteGarde -Id 'os-integrity' -Title 'Intégrité du système' -Source $source -Corps {
        $admin = $false
        try { $admin = [bool](Test-SanteAdministrator) } catch { $admin = $false }
        if (-not $admin) {
            return (ConvertTo-SanteSection -Id 'os-integrity' -Title 'Intégrité du système' -Status 'skipped' -Score $null -Summary 'Droits administrateur requis pour DISM.' -Recommendations @('Relancer Santé PC dans une session administrateur.') -Source $source)
        }
        $etat = ''
        $brut = ''
        if ($script:SanteCacheImagePret) {
            $etat = [string]$script:SanteCacheImageEtat
            $brut = 'Résultat repris du contrôle CheckHealth déjà exécuté.'
        }
        else {
            $exe = Get-SanteExecutable -Nom 'dism.exe'
            $brut = [string](Invoke-SanteProcess -Fichier $exe -Arguments '/Online /Cleanup-Image /CheckHealth' -Millisecondes 90000)
            $etat = Get-SanteVerdictDism -Texte $brut
        }
        $verdict = Get-SanteStatutImage -Etat $etat
        $recs = New-Object System.Collections.Generic.List[string]
        if ($verdict.Recommandation) { [void]$recs.Add([string]$verdict.Recommandation) }
        $metrics = New-Object System.Collections.Generic.List[object]
        [void]$metrics.Add((ConvertTo-SanteMetrique -Label 'DISM CheckHealth' -Value $(if ($etat) { $etat } else { 'inconnu' }) -Status $verdict.Status))
        $status = [string]$verdict.Status
        $score = $verdict.Score
        if ($script:SanteDeep) {
            $sfcExe = Get-SanteExecutable -Nom 'sfc.exe'
            $sfcTexte = ''
            try {
                $sfcTexte = [string](Invoke-SanteProcess -Fichier $sfcExe -Arguments '/scannow' -Millisecondes 180000)
            }
            catch { $sfcTexte = [string]$_.Exception.Message }
            $sfcEtat = Get-SanteVerdictSfc -Texte $sfcTexte
            $sfcStatut = 'skipped'
            if ($sfcEtat -eq 'OK') { $sfcStatut = 'ok' }
            elseif ($sfcEtat -eq 'Erreur') { $sfcStatut = 'critical' }
            [void]$metrics.Add((ConvertTo-SanteMetrique -Label 'sfc /scannow' -Value $sfcEtat -Status $sfcStatut))
            $brut = $brut + "`n" + (Get-SanteTexteCourt -Texte $sfcTexte -Max 2000)
            if ($sfcStatut -eq 'critical') {
                $status = 'critical'
                $score = 20
                [void]$recs.Add('Des fichiers protégés sont endommagés. sfc /scannow a été lancé parce que -Deep est demandé.')
            }
            $energieExe = Get-SanteExecutable -Nom 'powercfg.exe'
            $dest = Join-Path $env:TEMP 'sante-energy.html'
            $energie = ''
            try {
                $energie = [string](Invoke-SanteProcess -Fichier $energieExe -Arguments ('/energy /duration 10 /output "' + $dest + '"') -Millisecondes 120000)
            }
            catch { $energie = [string]$_.Exception.Message }
            finally {
                if (Test-Path -LiteralPath $dest -ErrorAction SilentlyContinue) {
                    Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue
                }
            }
            $compte = ConvertFrom-SanteEnergie -Texte $energie
            $enStatut = 'ok'
            if ($compte.Erreurs -gt 0) { $enStatut = 'warning' }
            elseif ($compte.Avertissements -gt 0) { $enStatut = 'info' }
            [void]$metrics.Add((ConvertTo-SanteMetrique -Label 'powercfg /energy' -Value ([string]$compte.Erreurs + ' erreur(s), ' + [string]$compte.Avertissements + ' avertissement(s)') -Status $enStatut))
            if ($compte.Erreurs -gt 0) {
                [void]$recs.Add("Le rapport d'énergie signale des erreurs. Relancer powercfg /energy pour le détail, hors de ce script.")
                if ($status -eq 'ok') { $status = 'warning'; if ($null -eq $score -or $score -gt 55) { $score = 55 } }
            }
            $brut = $brut + "`n" + (Get-SanteTexteCourt -Texte $energie -Max 1500)
        }
        else {
            [void]$recs.Add("sfc /scannow et powercfg /energy ne sont lancés qu'avec l'option -Deep.")
        }
        $faits = @()
        $constat = ConvertTo-SanteConstatSeuil -Verdict $verdict -Evidence 'DISM'
        if ($constat) { $faits = @($constat) }
        $resume = 'DISM CheckHealth : ' + $(if ($etat) { $etat } else { 'inconnu' }) + '.'
        ConvertTo-SanteSection -Id 'os-integrity' -Title 'Intégrité du système' -Status $status -Score $score -Summary $resume -Recommendations (Get-SanteListeTexte -Valeurs $recs.ToArray()) -Metrics $metrics.ToArray() -Findings $faits -Raw (Get-SanteTexteCourt -Texte $brut -Max 4000) -Source $source
    }
}

function Get-SanteDiagnostic {
    [CmdletBinding()]
    param()
    $liste = New-Object System.Collections.Generic.List[object]
    $plan = @(
        @{ Id = 'system'; Title = 'Système'; Source = 'système'; Action = { Get-SanteSectionSysteme } },
        @{ Id = 'cpu'; Title = 'Processeur'; Source = 'processeur'; Action = { Get-SanteSectionProcesseur } },
        @{ Id = 'ram'; Title = 'Mémoire vive'; Source = 'mémoire'; Action = { Get-SanteSectionMemoire } },
        @{ Id = 'ram-test'; Title = 'Test mémoire'; Source = 'test mémoire'; Action = { Get-SanteSectionTestMemoire } },
        @{ Id = 'storage'; Title = 'Stockage'; Source = 'stockage'; Action = { Get-SanteSectionStockage } },
        @{ Id = 'smart'; Title = 'Fiabilité des disques'; Source = 'SMART'; Action = { Get-SanteSectionSmart } },
        @{ Id = 'gpu'; Title = 'Carte graphique'; Source = 'GPU'; Action = { Get-SanteSectionGraphique } },
        @{ Id = 'battery'; Title = 'Batterie'; Source = 'batterie'; Action = { Get-SanteSectionBatterie } },
        @{ Id = 'thermal'; Title = 'Températures'; Source = 'températures'; Action = { Get-SanteSectionThermique } },
        @{ Id = 'network'; Title = 'Réseau'; Source = 'réseau'; Action = { Get-SanteSectionReseau } },
        @{ Id = 'security'; Title = 'Sécurité'; Source = 'sécurité'; Action = { Get-SanteSectionSecurite } },
        @{ Id = 'bios-firmware'; Title = 'BIOS et firmware'; Source = 'firmware'; Action = { Get-SanteSectionFirmware } },
        @{ Id = 'drivers'; Title = 'Pilotes et périphériques'; Source = 'pilotes'; Action = { Get-SanteSectionPilote } },
        @{ Id = 'windows-update'; Title = 'Mises à jour Windows'; Source = 'mises à jour'; Action = { Get-SanteSectionMiseAJour } },
        @{ Id = 'event-logs'; Title = 'Journaux'; Source = 'journaux'; Action = { Get-SanteSectionJournal } },
        @{ Id = 'bsod'; Title = 'Écrans bleus'; Source = 'écrans bleus'; Action = { Get-SanteSectionEcranBleu } },
        @{ Id = 'whea'; Title = 'Erreurs matérielles WHEA'; Source = 'WHEA'; Action = { Get-SanteSectionWhea } },
        @{ Id = 'reliability'; Title = 'Fiabilité'; Source = 'fiabilité'; Action = { Get-SanteSectionFiabilite } },
        @{ Id = 'startup'; Title = 'Démarrage'; Source = 'démarrage'; Action = { Get-SanteSectionDemarrage } },
        @{ Id = 'services'; Title = 'Services'; Source = 'services'; Action = { Get-SanteSectionService } },
        @{ Id = 'software'; Title = 'Logiciels installés'; Source = 'logiciels'; Action = { Get-SanteSectionLogiciel } },
        @{ Id = 'performance'; Title = 'Performances'; Source = 'performances'; Action = { Get-SanteSectionPerformance } },
        @{ Id = 'os-integrity'; Title = 'Intégrité du système'; Source = 'intégrité'; Action = { Get-SanteSectionIntegrite } }
    )
    foreach ($etape in $plan) {
        try {
            $section = & $etape.Action
            if ($null -eq $section) { throw 'Section vide.' }
            [void]$liste.Add($section)
        }
        catch {
            [void]$liste.Add((ConvertTo-SanteSectionRatee -Id ([string]$etape.Id) -Title ([string]$etape.Title) -Source ([string]$etape.Source) -Message ([string]$_.Exception.Message)))
        }
    }
    $liste.ToArray()
}

function New-SanteRapport {
    [CmdletBinding()]
    param(
        $Lignes,
        [Parameter(Mandatory = $true)][string]$Passe,
        $Options,
        $Sections
    )
    $machine = Get-SanteMachineId
    $label = $null
    if ($null -ne $Options -and $Options.Label) { $label = [string]$Options.Label }
    $modele = ''
    $bios = ''
    $windows = ''
    $uptime = ''
    if ($null -ne $script:SanteIdentity) {
        $modele = [string]$script:SanteIdentity.model
        $bios = [string]$script:SanteIdentity.bios
        $windows = [string]$script:SanteIdentity.windows
        $uptime = [string]$script:SanteIdentity.uptime
    }
    $etatResume = 'NonExécuté'
    $messageResume = ''
    $controles = New-Object System.Collections.Generic.List[object]
    foreach ($ligne in @($Lignes)) {
        if ($null -eq $ligne) { continue }
        $messageProtege = Protect-SanteMessage -Message ([string]$ligne.Message)
        $element = [pscustomobject]@{
            controle = [string]$ligne.Controle
            etat     = [string]$ligne.Etat
            message  = $messageProtege
        }
        [void]$controles.Add($element)
        if ([string]$ligne.Controle -eq 'Récapitulatif') {
            $etatResume = [string]$ligne.Etat
            $messageResume = $messageProtege
        }
    }
    $sectionsRapport = @()
    if ($null -ne $Sections) {
        $sectionsRapport = @($Sections | Where-Object { $null -ne $_ })
    }
    $corps = [pscustomobject]@{
        schemaVersion = 2
        scriptVersion = [string]$script:SanteVersion
        collectedAt   = (Get-SanteHorodatageLocal)
        pass          = $Passe
        machineId     = [string]$machine.machineId
        machineIdWeak = [bool]$machine.machineIdWeak
        label         = $label
        identity      = [pscustomobject]@{
            model   = $modele
            bios    = $bios
            windows = $windows
            uptime  = $uptime
        }
        summary       = [pscustomobject]@{
            etat    = $etatResume
            message = $messageResume
        }
        controls      = $controles.ToArray()
        sections      = $sectionsRapport
    }
    $null = Protect-SanteValeur -Valeur $corps
    $json = Protect-SanteTailleJson -Corps $corps
    [pscustomobject]@{
        Json          = [string]$json
        Pass          = $Passe
        MachineId     = [string]$machine.machineId
        MachineIdWeak = [bool]$machine.machineIdWeak
        Label         = $label
        SummaryEtat   = $etatResume
        ControlCount  = $controles.Count
        Controls      = $controles.ToArray()
    }
}

function Save-SanteRapportLocal {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$Json)
    try {
        $dossier = $env:TEMP
        if (-not $dossier) { $dossier = [IO.Path]::GetTempPath() }
        $nom = 'sante-pc-report-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.json'
        $chemin = Join-Path $dossier $nom
        if (Test-Path -LiteralPath $chemin) {
            $nom = 'sante-pc-report-' + (Get-Date).ToString('yyyyMMdd-HHmmss-fff') + '.json'
            $chemin = Join-Path $dossier $nom
        }
        $encodage = New-Object System.Text.UTF8Encoding $false
        [IO.File]::WriteAllText($chemin, $Json, $encodage)
        $chemin
    }
    catch {
        Write-Warning ('Rapport local non écrit : ' + [string]$_.Exception.Message)
        $null
    }
}

function Read-SanteJeton {
    [CmdletBinding()]
    param()
    try {
        $secure = Read-Host -AsSecureString -Prompt 'Jeton d''enrôlement'
    }
    catch {
        Write-Warning 'Jeton non saisi.'
        return $null
    }
    if ($null -eq $secure -or $secure.Length -eq 0) { return $null }
    $pointeur = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try {
        [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointeur)
    }
    finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointeur)
    }
}

function Test-SanteEnvoiDemande {
    [CmdletBinding()]
    param($Options)
    if ($null -eq $Options) { return $false }
    if ($Options.NoUpload) { return $false }
    if ($Options.Token) { return $true }
    if ($Options.Launch) { return $true }
    [bool]$Options.Upload
}

function Resolve-SanteJetonEnvoi {
    [CmdletBinding()]
    param($Options)
    if ($null -eq $Options) { return $null }
    if ($Options.NoUpload) { return $null }
    $jeton = $null
    if ($Options.Token) { $jeton = ([string]$Options.Token).Trim() }
    if (-not $jeton) { return $null }
    $jeton
}

function Write-SanteApercuEnvoi {
    [CmdletBinding()]
    param(
        $Rapport,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Jeton,
        [AllowEmptyString()][string]$Launch
    )
    Write-Host ('Passe : ' + [string]$Rapport.Pass)
    Write-Host ('Récapitulatif : ' + [string]$Rapport.SummaryEtat)
    Write-Host ('Contrôles : ' + [string]$Rapport.ControlCount)
    $ligneId = 'machineId : ' + [string]$Rapport.MachineId
    if ($Rapport.Label) { $ligneId = $ligneId + ' — ' + [string]$Rapport.Label }
    Write-Host $ligneId
    if ($Rapport.MachineIdWeak) { Write-Host 'Identifiant peu stable' }
    foreach ($controle in @($Rapport.Controls)) {
        Write-Host ([string]$controle.controle + ' : ' + [string]$controle.etat)
    }
    Write-Host ('Destination : ' + $script:SanteIngestUrl)
    if ($Jeton) {
        Write-Host ('Jeton : ' + (Get-SanteApercuJeton -Jeton $Jeton))
    }
    elseif ($Launch) {
        $apercu = [string]$Launch
        if ($apercu.Length -gt 12) { $apercu = $apercu.Substring(0, 12) + [string][char]0x2026 }
        Write-Host ('Autorisation : identifiant de lancement ' + $apercu)
    }
    else {
        Write-Host 'Autorisation : adresse IP publique (liste blanche de la console)'
    }
}

function Send-SanteRapport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Json,
        [AllowEmptyString()][string]$Jeton,
        [AllowEmptyString()][string]$Launch
    )
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072
    $encodage = New-Object System.Text.UTF8Encoding $false
    $corps = $encodage.GetBytes($Json)
    $entetes = @{}
    if ($Jeton) { $entetes['Authorization'] = 'Bearer ' + $Jeton }
    elseif ($Launch) { $entetes['X-Sante-Launch'] = $Launch }
    try {
        $reponse = Invoke-RestMethod -Uri $script:SanteIngestUrl -Method Post -ContentType 'application/json; charset=utf-8' -Headers $entetes -Body $corps -TimeoutSec 30
        $identifiant = ''
        if ($null -ne $reponse -and $null -ne $reponse.reportId) {
            $identifiant = [string]$reponse.reportId
        }
        Write-Host ('Envoyé ' + $identifiant)
    }
    catch {
        $statut = ''
        try {
            if ($null -ne $_.Exception.Response -and $null -ne $_.Exception.Response.StatusCode) {
                $statut = [string]([int]$_.Exception.Response.StatusCode)
            }
        }
        catch { $statut = '' }
        $detail = [string]$_.Exception.Message
        if ($Jeton -and $detail.Contains($Jeton)) {
            $detail = $detail.Replace($Jeton, (Get-SanteApercuJeton -Jeton $Jeton))
        }
        if ($statut) {
            Write-Warning ('Envoi non abouti (' + $statut + '). ' + $detail)
        }
        else {
            Write-Warning ('Envoi non abouti. ' + $detail)
        }
    }
}

function Publish-SanteEnvironnementEnfant {
    [CmdletBinding()]
    param($Options)
    $anciensProcess = @{
        SANTE_TOKEN      = $env:SANTE_TOKEN
        SANTE_LABEL      = $env:SANTE_LABEL
        SANTE_LAUNCH     = $env:SANTE_LAUNCH
        SANTE_NO_UPLOAD  = $env:SANTE_NO_UPLOAD
        SANTE_UPLOAD     = $env:SANTE_UPLOAD
        SANTE_PASSE                 = $env:SANTE_PASSE
        SANTE_RELAUNCHED            = $env:SANTE_RELAUNCHED
        SANTE_DEEP                  = $env:SANTE_DEEP
        SANTE_SCHEDULE_MEMORY_TEST  = $env:SANTE_SCHEDULE_MEMORY_TEST
    }
    $env:SANTE_PASSE = 'Complete'
    $env:SANTE_RELAUNCHED = '1'
    if ($null -ne $Options -and $Options.Token) { $env:SANTE_TOKEN = [string]$Options.Token }
    if ($null -ne $Options -and $Options.Label) { $env:SANTE_LABEL = [string]$Options.Label }
    if ($null -ne $Options -and $Options.Launch) { $env:SANTE_LAUNCH = [string]$Options.Launch }
    if ($null -ne $Options -and $Options.NoUpload) {
        $env:SANTE_NO_UPLOAD = '1'
        Remove-Item Env:\SANTE_UPLOAD -ErrorAction SilentlyContinue
    }
    elseif ($null -ne $Options -and ($Options.Upload -or $Options.Token)) {
        Remove-Item Env:\SANTE_NO_UPLOAD -ErrorAction SilentlyContinue
        if ($Options.Upload) { $env:SANTE_UPLOAD = '1' }
    }
    if ($null -ne $Options -and $Options.Deep) { $env:SANTE_DEEP = '1' }
    else { Remove-Item Env:\SANTE_DEEP -ErrorAction SilentlyContinue }
    if ($null -ne $Options -and $Options.ScheduleMemoryTest) { $env:SANTE_SCHEDULE_MEMORY_TEST = '1' }
    else { Remove-Item Env:\SANTE_SCHEDULE_MEMORY_TEST -ErrorAction SilentlyContinue }
    $voulus = @{
        SANTE_TOKEN      = $env:SANTE_TOKEN
        SANTE_LABEL      = $env:SANTE_LABEL
        SANTE_LAUNCH     = $env:SANTE_LAUNCH
        SANTE_NO_UPLOAD  = $env:SANTE_NO_UPLOAD
        SANTE_UPLOAD     = $env:SANTE_UPLOAD
        SANTE_PASSE                 = $env:SANTE_PASSE
        SANTE_RELAUNCHED            = $env:SANTE_RELAUNCHED
        SANTE_DEEP                  = $env:SANTE_DEEP
        SANTE_SCHEDULE_MEMORY_TEST  = $env:SANTE_SCHEDULE_MEMORY_TEST
    }
    $anciensUser = @{}
    foreach ($nom in @($voulus.Keys)) {
        try {
            $anciensUser[$nom] = [Environment]::GetEnvironmentVariable($nom, 'User')
            $valeur = $voulus[$nom]
            if ($null -eq $valeur -or [string]$valeur -eq '') {
                [Environment]::SetEnvironmentVariable($nom, $null, 'User')
            }
            else {
                [Environment]::SetEnvironmentVariable($nom, [string]$valeur, 'User')
            }
        }
        catch { $null = $_.Exception.Message }
    }
    [pscustomobject]@{
        Process = $anciensProcess
        User    = $anciensUser
    }
}

function Restore-SanteEnvironnementEnfant {
    [CmdletBinding()]
    param($Etat)
    if ($null -eq $Etat) { return }
    foreach ($nom in @($Etat.User.Keys)) {
        try {
            $valeur = $Etat.User[$nom]
            if ($null -eq $valeur -or [string]$valeur -eq '') {
                [Environment]::SetEnvironmentVariable($nom, $null, 'User')
            }
            else {
                [Environment]::SetEnvironmentVariable($nom, [string]$valeur, 'User')
            }
        }
        catch { $null = $_.Exception.Message }
    }
    foreach ($nom in @($Etat.Process.Keys)) {
        $valeur = $Etat.Process[$nom]
        if ($null -eq $valeur -or [string]$valeur -eq '') {
            Remove-Item -Path ('Env:\' + $nom) -ErrorAction SilentlyContinue
        }
        else {
            Set-Item -Path ('Env:\' + $nom) -Value ([string]$valeur)
        }
    }
}

function Invoke-SantePc {
    [CmdletBinding()]
    param(
        [ValidateSet('Rapide', 'Complete')]
        [string]$Passe = 'Rapide',
        [switch]$Relancer,
        $Options
    )
    $ErrorActionPreference = 'Continue'
    $ProgressPreference = 'SilentlyContinue'
    Write-Host ('Santé PC ' + $script:SanteVersion)
    Write-Host $script:SanteUrl

    if ($null -eq $Options) { $Options = Get-SanteOptions -Arguments @() }
    $script:SanteCacheImagePret = $false
    $script:SanteCacheImageEtat = $null
    $script:SanteDeep = $false
    $script:SanteMemoireTest = $false
    if ($null -ne $Options) {
        $script:SanteDeep = [bool]$Options.Deep
        $script:SanteMemoireTest = [bool]$Options.ScheduleMemoryTest
    }
    if ($Passe -eq 'Complete') { $script:SanteDelaiMs = 20000 } else { $script:SanteDelaiMs = 12000 }

    if (($Passe -eq 'Complete') -and $Relancer) {
        $admin = $false
        try { $admin = [bool](Test-SanteAdministrator) }
        catch { $admin = $false }
        if ((-not $admin) -and ($env:SANTE_RELAUNCHED -ne '1')) {
            $relance = Start-SanteElevation -Options $Options
            if ($relance) { return }
        }
    }

    $sessionElevee = $false
    try { $sessionElevee = [bool](Test-SanteAdministrator) } catch { $sessionElevee = $false }
    if (-not $sessionElevee) {
        Write-Warning "Session non élevée : les lectures qui exigent l'administrateur sont ignorées, le reste est collecté."
    }

    $lignes = New-Object System.Collections.Generic.List[object]
    Add-SanteLignes $lignes (Get-SanteIdentite)
    Add-SanteLignes $lignes (Get-SanteDisque)
    Add-SanteLignes $lignes (Get-SanteBatterie)
    Add-SanteLignes $lignes (Get-SantePeripheriques)
    Add-SanteLignes $lignes (Get-SantePilotes)
    Add-SanteLignes $lignes (Get-SanteServices)
    Add-SanteLignes $lignes (Get-SanteJournal)
    Add-SanteLignes $lignes (Get-SanteDefender)
    Add-SanteLignes $lignes (Get-SanteSecureBoot)
    Add-SanteLignes $lignes (Get-SanteCheckHealth)
    Add-SanteLignes $lignes (Get-SanteRedemarrage)
    Add-SanteLignes $lignes (Get-SanteEchecsPaquets)
    if ($Passe -eq 'Complete') {
        Add-SanteLignes $lignes (Get-SanteCompteursDisque)
        Add-SanteLignes $lignes (Get-SanteJournalDisque)
        Add-SanteLignes $lignes (Get-SanteWhea)
        Add-SanteLignes $lignes (Get-SanteArrets)
        Add-SanteLignes $lignes (Get-SantePiloteGraphique)
        Add-SanteLignes $lignes (Get-SantePiloteNonCharge)
        Add-SanteLignes $lignes (Get-SantePiloteBloque)
        Add-SanteLignes $lignes (Get-SanteFiabilite)
        Add-SanteLignes $lignes (Get-SanteTemperatures)
        Add-SanteLignes $lignes (Get-SanteScanHealth)
        Add-SanteLignes $lignes (Get-SanteFichiersProteges)
        Add-SanteLignes $lignes (Get-SanteEtatPaquets)
        Add-SanteLignes $lignes (Get-SanteRapportBatterie)
    }
    $sections = @()
    try { $sections = @(Get-SanteDiagnostic) }
    catch {
        $sections = @((ConvertTo-SanteSectionRatee -Id 'system' -Title 'Système' -Source 'diagnostic' -Message ([string]$_.Exception.Message)))
    }
    Add-SanteLignes $lignes (Get-SanteSummary -Lignes $lignes.ToArray())
    try {
        $rapport = New-SanteRapport -Lignes $lignes.ToArray() -Passe $Passe -Options $Options -Sections $sections
        $cheminRapport = Save-SanteRapportLocal -Json $rapport.Json
        if ($cheminRapport) { Write-Host ('Rapport local : ' + $cheminRapport) }
        if (Test-SanteEnvoiDemande -Options $Options) {
            $jetonEnvoi = Resolve-SanteJetonEnvoi -Options $Options
            $launchEnvoi = $null
            if ($null -ne $Options -and $Options.Launch) { $launchEnvoi = [string]$Options.Launch }
            Write-SanteApercuEnvoi -Rapport $rapport -Jeton $jetonEnvoi -Launch $launchEnvoi
            Send-SanteRapport -Json $rapport.Json -Jeton $jetonEnvoi -Launch $launchEnvoi
            $jetonEnvoi = $null
            $launchEnvoi = $null
        }
    }
    catch {
        Write-Warning ('Rapport local incomplet : ' + [string]$_.Exception.Message)
    }
    foreach ($ligne in $lignes) { $ligne }
}

$santeInvocation = ''
if ($null -ne $MyInvocation -and $null -ne $MyInvocation.InvocationName) {
    $santeInvocation = [string]$MyInvocation.InvocationName
}
$santeLigne = ''
if ($null -ne $MyInvocation -and $null -ne $MyInvocation.Line) {
    $santeLigne = [string]$MyInvocation.Line
}
$santePoint = $false
if ($santeInvocation -eq '.') { $santePoint = $true }
if ($santeLigne -match '^\s*\.\s') { $santePoint = $true }
if (-not $santePoint) {
    $ErrorActionPreference = 'Continue'
    $santeOptions = Get-SanteOptions -Arguments @($args)
    Invoke-SantePc -Passe $santeOptions.Passe -Relancer -Options $santeOptions
}
