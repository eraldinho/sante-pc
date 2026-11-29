# Santé PC

Lecture seule de l'état d'un PC Windows. La passe rapide et la passe complète constatent des traces déjà enregistrées par le système. L'outil ne répare rien et ne teste pas le matériel sous charge.

Version figée : `2.0.0`.

Commande de lancement, après création du tag `v2.0.0` :

`https://raw.githubusercontent.com/eraldinho/sante-pc/v2.0.0/go.ps1`

Le fichier exécuté est `sante.ps1` du tag `v2.0.0`. `sante.ps1.sha256` contient l'empreinte SHA-256 de ses octets, BOM compris, sous la forme `<HASH>  sante.ps1`. `sante.ps1` conserve ce BOM pour qu'une exécution locale (`powershell -File`) lise correctement les accents sous Windows PowerShell 5.1. `go.ps1` est en UTF-8 sans BOM, afin que `irm … | iex` n'interprète pas le BOM comme une commande ; il retire le BOM de `sante.ps1` avant `iex`. `tests/` et `tools/` ne sont pas chargés par le script.

## Lancement

Passe rapide :

```powershell
irm https://raw.githubusercontent.com/eraldinho/sante-pc/v2.0.0/go.ps1 | iex
```

Passe complète :

```powershell
$env:SANTE_PASSE = 'Complete'; irm https://raw.githubusercontent.com/eraldinho/sante-pc/v2.0.0/go.ps1 | iex
```

`go.ps1` contient l'empreinte attendue de `sante.ps1` et refuse de l'exécuter si elle ne correspond pas.

La commande longue reste disponible : elle télécharge les octets, les compare à l'empreinte publiée, puis exécute. Une empreinte différente interrompt avant toute exécution.

```powershell
$u = 'https://raw.githubusercontent.com/eraldinho/sante-pc/v2.0.0/sante.ps1'
$bytes = (New-Object Net.WebClient).DownloadData($u)
$attendu = ((New-Object Net.WebClient).DownloadString("$u.sha256")).Trim().Split()[0]
$obtenu = (Get-FileHash -InputStream ([IO.MemoryStream]::new($bytes)) -Algorithm SHA256).Hash
if ($obtenu -ne $attendu) { throw "Empreinte inattendue" }
iex ([Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF))
```

Cette commande lance aussi la passe rapide dans la session courante.

Pour la passe complète avec la commande longue, définir la variable avant le téléchargement :

```powershell
$env:SANTE_PASSE = 'Complete'
```


Sur une copie locale déjà présente : `powershell -File .\sante.ps1 Complete`.

## Envoi vers la console

L'envoi est optionnel et n'a lieu que s'il est demandé. Sans jeton et sans demande d'envoi, le script ne contacte pas la console : le tableau local est le seul résultat, comme en 1.0.0. Aucun secret n'est écrit dans `sante.ps1` ni dans `go.ps1`.

Avec un jeton :

```powershell
$env:SANTE_TOKEN = 'spc_…'
$env:SANTE_LABEL = 'Atelier 12'
irm https://raw.githubusercontent.com/eraldinho/sante-pc/v2.0.0/go.ps1 | iex
```

Sans jeton, depuis une adresse IP publique inscrite dans Réglages de la console (le serveur décide) :

```powershell
$env:SANTE_UPLOAD = '1'
$env:SANTE_LABEL = 'Atelier 12'
irm https://raw.githubusercontent.com/eraldinho/sante-pc/v2.0.0/go.ps1 | iex
```

`$env:SANTE_ENVOI = '1'` est un alias de `$env:SANTE_UPLOAD`. Les mêmes réglages existent en arguments, pour une copie locale : `-Token`, `-Label`, `-Upload`, `-NoUpload`. L'environnement l'emporte sur `-Token` et `-Label` quand il est posé. `-NoUpload` ou `$env:SANTE_NO_UPLOAD = '1'` interdit tout envoi, même si un jeton est présent ou si l'adresse IP est autorisée. `-Upload` ou `$env:SANTE_UPLOAD = '1'` demande l'envoi : avec un jeton s'il est déjà connu, sinon sans jeton, l'autorisation se faisant alors par l'adresse IP publique du PC.


Depuis une adresse publique autorisée, la page « Lancer une analyse » de la console (`/lancer`) prépare le lancement : elle réserve une référence unique, puis propose un fichier `.cmd` à double-cliquer ou une commande unique à coller dans Win+R. Le lanceur pose `$env:SANTE_LAUNCH`, `$env:SANTE_LABEL` et les options cochées, puis exécute `go.ps1` de cette version. L'envoi s'attache à la référence réservée. L'identifiant de lancement n'est valable qu'une fois, pendant deux heures.


Le libellé fait au plus 80 caractères. Il sert à reconnaître le PC dans la console, avec le modèle. Le nom d'ordinateur n'est ni lu pour être stocké, ni envoyé.

Avant l'envoi, l'écran affiche la passe, l'état du récapitulatif, le nombre de contrôles, leur état, le `machineId`, le libellé s'il existe, l'adresse de la fonction, et soit le préfixe du jeton, soit la mention que l'autorisation passe par l'adresse IP. Le rapport JSON est toujours écrit dans `$env:TEMP\sante-pc-report-yyyyMMdd-HHmmss.json`, qu'il y ait envoi ou non. Ce fichier ne contient pas le jeton. Un échec réseau, un refus ou un délai est un avertissement : le tableau et le fichier local restent. Chaque envoi réussi est conservé dans l'historique du PC sur la console (un rapport par exécution, identifié par le `machineId`).

`machineId` est l'empreinte SHA-256 de l'UUID SMBIOS, ou du numéro de série si l'UUID est vide ou générique. Si aucun des deux n'est lisible, l'empreinte porte sur le modèle, le BIOS et le libellé Windows, et elle est marquée peu stable. Le numéro de série et l'UUID ne figurent pas dans le JSON. Les chemins de profil et le HTML de batterie sont masqués dans les messages.

L'adresse d'envoi est `https://sante-pc-eg.web.app/api/ingestReport`. Le script envoie un `POST` JSON après avoir activé TLS 1.2, avec l'en-tête `Authorization: Bearer` seulement si un jeton est présent, ou `X-Sante-Launch` si un identifiant de lancement a été fourni (`$env:SANTE_LAUNCH` ou `-Launch`). Il n'écrit pas dans Firestore.

Une passe complète élevée reprend le jeton, le libellé et les drapeaux d'envoi par les variables d'environnement du processus administrateur. Le jeton n'est pas placé sur la ligne de commande.


La passe complète demande l'administrateur. Sans ces droits, le script copie `sante.ps1` dans `$env:TEMP`, retire la marque du Web (`Unblock-File`) et se relance avec `Start-Process powershell.exe -Verb RunAs -File`. Si la demande est annulée, les contrôles qui exigent l'administrateur restent `NonExécuté`.

## Résultat

Un objet par contrôle, affiché en tableau :

| Propriété | Contenu |
|---|---|
| `Controle` | Nom stable du contrôle |
| `Etat` | `OK`, `Attention`, `Erreur` ou `NonExécuté` |
| `Message` | La trace lue, ou la raison pour laquelle le contrôle n'a pas tourné |

`OK` veut dire que la lecture a eu lieu et que rien d'anormal n'y figure. Le code de sortie du processus n'est pas utilisé. L'objet `Récapitulatif` porte le pire état, dans l'ordre `OK` < `Attention` < `Erreur`. `NonExécuté` ne relève pas cet ordre et reste visible dans le tableau. Quand aucun contrôle n'est en `Erreur`, le résumé ajoute : `Un rapport sans trace n'innocente pas le matériel.`

Un contrôle qui exige l'administrateur et qui n'a pas pu tourner est `NonExécuté`. Il n'est jamais `OK`.

## Passe rapide

Lecture seule. Elle tourne sans administrateur, sauf `CheckHealth`. Les sections v2 sont lues dans les deux passes ; chacune a un délai max, la passe rapide vise quelques minutes.

- **Identité** : modèle, BIOS, version de Windows, uptime. Lecture réussie : `OK`. Lecture vide : `NonExécuté`.
- **Disque** : espace libre par volume. Moins de 10 % libre, ou moins de 20 Go sur le volume système : `Attention`. Moins de 5 % : `Erreur`. Le seuil de 20 Go ne s'applique pas aux autres volumes. Moins de 5 % l'emporte sur le seuil de 20 Go.
- **Batterie** : charge, et usure = 1 − capacité pleine / capacité prévue. Usure supérieure à 20 % : `Attention`. Supérieure à 40 %, ou charge impossible (capacité pleine nulle alors que la capacité prévue est connue, ou charge illisible) : `Erreur`. Aucune batterie : `NonExécuté`, message `aucune batterie`.
- **Périphériques** : codes 10, 28, 31, 39 et 43 : `Erreur`. Code 22 : `Attention`. Un autre code non nul, ou un statut Error ou Degraded : `Attention`.
- **Pilotes** : version, date, éditeur et fichier `.sys` pour chaque appareil en défaut. L'état suit le périphérique. Une date ancienne seule ne change pas l'état.
- **Services** : démarrage Automatique arrêté : `Attention`. Manual et Automatique différé sont ignorés.
- **Journal** : System et Application, Critique et Erreur, 48 heures. Rien : `OK`. Au moins une Erreur et aucune Critique : `Attention`. Au moins une Critique : `Erreur`.
- **Defender** : moteur, signatures, protection temps réel, âge du dernier scan. Temps réel inactif ou signatures de plus de 7 jours : `Attention`. L'âge du scan est cité, il n'est pas noté.
- **SecureBoot** : désactivé : `Attention`.
- **CheckHealth** : `Healthy` est `OK` et le message dit que le magasin n'a pas été parcouru. `Repairable` ou `NonRepairable` : `Erreur`. Administrateur requis.
- **Redémarrage** : clé `RebootPending` ou `SessionsPending` : `Attention`, libellé `redémarrage en attente`.
- **ÉchecsPaquets** : journal Setup, fournisseur `Microsoft-Windows-Servicing`, événement 3, 14 jours. Chaque événement est une `Erreur`, avec le nom du paquet et le HRESULT.

## Passe complète

Tout ce qui précède, plus les lectures suivantes. Plusieurs minutes. Administrateur requis pour l'ensemble. Les contrôles qui lisent le magasin, `sfc`, les paquets en ligne ou les compteurs de fiabilité refusent de répondre `OK` sans droits.

- **CompteursDisque** : usure, température, erreurs de lecture et d'écriture, échec prédit (`HealthStatus` Unhealthy). Erreur non corrigée ou échec prédit : `Erreur`. Usure SMART supérieure à 80 % : `Attention`. La température est citée, elle n'est pas notée.
- **JournalDisque** : fournisseurs NTFS, `disk`, `stornvme`, `storahci`, niveaux Critique et Erreur, 14 jours. Au moins un événement : `Erreur`.
- **WHEA** : `Microsoft-Windows-WHEA-Logger`, 30 jours. Rien : `OK`. Erreur corrigée : `Attention`. Erreur non corrigée, message fatal, ou niveau Critique : `Erreur`.
- **Arrêts** : `Kernel-Power` 41, `WER-SystemErrorReporting` 1001, minidumps de `C:\Windows\Minidump`, 30 jours. Un seul 41, sans écran bleu ni minidump : `Attention`. Un écran bleu, un minidump, ou plusieurs 41 : `Erreur`. Si le message contient un `.sys` ou un code `0xD1`, `0x9F`, `0x116`, `0x124`, `0x9C`, `0x1A`, le texte le cite.
- **PiloteGraphique** : Display 4101 et `LiveKernelEvent` 141, comptés ensemble, 30 jours. Une occurrence : `Attention`. Deux ou plus : `Erreur`.
- **PiloteNonChargé** : `Kernel-PnP` 219, `Service Control Manager` 7000 ou 7026, 14 jours : `Erreur`.
- **PiloteBloqué** : journal `Microsoft-Windows-CodeIntegrity/Operational`, événements 3033, 3034, 3076, 3077 et 3089, 30 jours : `Erreur`. Les autres événements de ce journal ne sont pas des blocages.
- **Fiabilité** : indice le plus récent. Inférieur à 5 : `Attention`.
- **Températures** : une sonde ou un ventilateur exploitable : `OK`. Aucune sonde exploitable : `NonExécuté`, message `aucune sonde exposée`. Ce n'est pas un défaut, et il n'y a pas de seuil.
- **ScanHealth** : même barème que `CheckHealth`. `Healthy` précise que le magasin a été parcouru.
- **FichiersProtégés** : `sfc /verifyonly`. Le verdict est le texte de la commande (sortie et ajout du journal CBS), pas son code de sortie. Violation : `Erreur`.
- **ÉtatPaquets** : `Superseded` est ignoré. `PartiallyInstalled` : `Erreur`. `InstallPending` ou `UninstallPending` sans redémarrage en attente : `Erreur`. Avec redémarrage en attente : `Attention`.
- **RapportBatterie** : `powercfg /batteryreport`. Le chemin du HTML est dans le message.

## Codes HRESULT

Le message reprend le code numérique. Le libellé l'accompagne quand il est connu.

| Code | Libellé |
|---|---|
| `0x80073712` | Magasin de composants incohérent |
| `0x800f0831` | Magasin CBS corrompu |
| `0x800f081f` | Fichiers sources introuvables |
| `0x80073701` | Composant manquant |
| `0x800736CC` | Empreinte de fichier différente du manifeste |
| `0x800f0830` | Image plus réparable par l'entretien |
| `0x800f0982` à `0x800f0988` | Échec d'un delta de mise à jour cumulative |

## Rapport v2

Le JSON envoyé et le fichier local gardent le contrat 1.x (`schemaVersion` passe à `2`) et ajoutent `sections`. L'import actuel continue de trouver `controls`, `identity`, `summary`, `pass`, `machineId` et `label`. Le rendu web peut afficher chaque section sans la connaître : accordéon replié (titre, pastille, score, résumé), puis métriques, tableaux, constats, recommandations, sortie brute et source.

Une section a la forme suivante.

| Champ | Contenu |
|---|---|
| `id` | Identifiant stable, kebab-case |
| `title` | Titre français |
| `status` | `ok`, `warning`, `critical`, `info` ou `skipped` |
| `score` | 0 à 100, ou `null` |
| `summary` | Une phrase |
| `recommendations` | Actions proposées |
| `metrics` | `{ label, value, status }` |
| `tables` | `{ title, columns, rows }` |
| `findings` | `{ severity, message, evidence }` |
| `raw` | Sortie d'outil, tronquée à 64 Kio |
| `source` | Cmdlets ou outils lus |
| `durationMs` | Durée de la collecte |

`docs/exemple-rapport-v2.json` est un rapport anonymisé complet, pour le site.

Sections produites :

| id | Lecture |
|---|---|
| `system` | `Get-ComputerInfo`, `Win32_OperatingSystem`, `SoftwareLicensingProduct`, uptime |
| `cpu` | `Win32_Processor` : charge, fréquence, virtualisation |
| `ram` | `Win32_PhysicalMemory` (slot, taille, vitesse configurée et max, fabricant, référence), `Win32_PhysicalMemoryArray`, utilisation, fichier d'échange |
| `ram-test` | Journal `Microsoft-Windows-MemoryDiagnostics-Results` 1101/1201/1202, WHEA 17/18/19/47, BugCheck 1001 et codes mémoire |
| `storage` | `Get-PhysicalDisk`, `Get-Disk`, `Get-Partition`, `Get-Volume`, `fsutil behavior query DisableDeleteNotify` |
| `smart` | `Get-StorageReliabilityCounter` : usure, température, erreurs, heures |
| `gpu` | `Win32_VideoController` : pilote, version, date |
| `battery` | `powercfg /batteryreport /xml`, repli WMI : capacité prévue, pleine charge, cycles, usure |
| `thermal` | `MSAcpi_ThermalZoneTemperature` si la sonde existe |
| `network` | `Get-NetAdapter`, `Get-NetIPConfiguration`, `Get-NetAdapterStatistics`, TCP 443, DNS, `netsh wlan show interfaces` |
| `security` | `Get-MpComputerStatus`, `Get-MpThreatDetection`, `Get-NetFirewallProfile`, `Get-BitLockerVolume` (sans clé), `Confirm-SecureBootUEFI`, `Get-Tpm`, UAC, `Get-SmbServerConfiguration` |
| `bios-firmware` | `Win32_BIOS`, mode UEFI |
| `drivers` | `Get-PnpDevice` en erreur ou statut inconnu, `ConfigManagerErrorCode` |
| `windows-update` | `Get-HotFix`, redémarrage en attente, service `wuauserv` |
| `event-logs` | `Get-WinEvent` : critiques et erreurs sur 30 jours, regroupées par source ; Kernel-Power 41, Disk 7/51/153, Ntfs 55 |
| `bsod` | BugCheck 1001, minidumps, codes `0x1A`, `0x50`, `0x0A`, `0x3B`, `0x124` |
| `whea` | `Microsoft-Windows-WHEA-Logger`, en particulier 17, 18, 19 et 47 |
| `reliability` | `Win32_ReliabilityStabilityMetrics`, `Win32_ReliabilityRecords` |
| `startup` | `Win32_StartupCommand`, tâches hors Microsoft, Diagnostics-Performance 100 |
| `services` | services Automatique arrêtés |
| `software` | registre Uninstall 32 et 64 bits |
| `performance` | `Get-Counter` et compteurs formatés : CPU, disque, mémoire disponible |
| `os-integrity` | `DISM /Online /Cleanup-Image /CheckHealth` |

Les contrôles historiques (`Identité`, `Disque`, `Journal`, etc.) ne changent pas de barème. Leurs seuils restent ceux des passes rapide et complète, plus haut dans ce fichier. Les seuils ci-dessous notent les sections.

| Sujet | Attention | Critique |
|---|---|---|
| Espace disque | moins de 10 % libre, ou moins de 20 Go sur le volume système | moins de 5 % |
| Mémoire utilisée | à partir de 85 % | à partir de 95 % |
| Vitesse des barrettes | vitesse configurée inférieure à 90 % de la vitesse max | |
| Charge CPU (instantané) | à partir de 90 % | à partir de 98 % |
| Usure SMART | au-dessus de 80 % | au-dessus de 90 %, ou erreur non corrigée, ou échec prédit |
| Température disque | à partir de 60 °C | à partir de 70 °C |
| Zone thermique ACPI | à partir de 85 °C | à partir de 95 °C |
| Usure batterie | au-dessus de 20 % et jusqu'à 40 % ; 500 cycles, et 800 cycles | au-dessus de 40 %, ou charge impossible |
| Licence Windows | grâce ou notification | sans licence, hors tolérance ou non authentique |
| Journaux, 30 jours | au moins une critique, plus de 10 erreurs, un Kernel-Power 41, un NTFS 55 | événement disque 7, 51 ou 153 ; plus de 3 NTFS 55 ; plus de 3 critiques ; plus de 50 erreurs ; au moins deux Kernel-Power 41 |
| Indice de fiabilité | inférieur à 5 | |
| TRIM | `DisableDeleteNotify = 1` | |
| SMBv1 | | protocole activé |
| UAC | élévation sans confirmation | `EnableLUA` à 0 |
| BitLocker | protection arrêtée sur le volume système | |
| Defender | temps réel inactif, ou signatures de plus de 7 jours | |
| Secure Boot | désactivé | |
| Démarrage | plus de 60 s, ou plus de 15 programmes | plus de 120 s, ou plus de 25 programmes |
| Mémoire | WHEA corrigé, ou aucun test enregistré (`info`) | erreur du diagnostic Windows, bugcheck mémoire, WHEA non corrigé |
| Mises à jour | plus de 45 jours, redémarrage en attente, ou `wuauserv` automatique arrêté | plus de 90 jours |
| Réseau | pas de lien, échec Internet ou DNS, erreurs de carte | plus de 100 erreurs |
| Pare-feu | un profil désactivé | tous les profils désactivés |
| TPM | absent ou pas prêt | |
| Pilote graphique | plus de 18 mois | |
| Firmware | plus de 5 ans, ou démarrage BIOS hérité | |
| Services | au moins un Automatique arrêté (les différés sont ignorés) | |
| Performance | CPU à partir de 90 %, disque à partir de 80 %, moins de 1 Go ou 10 % de mémoire libre | CPU à partir de 98 %, disque à partir de 95 %, moins de 500 Mo ou 5 % |
| DISM | | `Repairable` ou `NonRepairable` |
| Périphériques | autre code non nul, ou statut Error / Unknown | codes 10, 28, 31, 39 et 43 |

`skipped` : la lecture n'a pas pu avoir lieu (droits, délai, matériel absent). `info` : fait utile qui n'est pas une panne (inventaire logiciel, virtualisation désactivée, aucun test mémoire).

## Options -Deep et -ScheduleMemoryTest

Par défaut le script ne modifie pas le système. Il ne lance ni `sfc /scannow`, ni `powercfg /energy`, ni `mdsched`.

`-Deep` (ou `$env:SANTE_DEEP = '1'`) ajoute, en plus de DISM CheckHealth :

- `sfc /scannow`, qui peut réparer des fichiers protégés ;
- `powercfg /energy /duration 10`, dont seul le décompte d'erreurs et d'avertissements est conservé. Le HTML est effacé.

`-ScheduleMemoryTest` (ou `$env:SANTE_SCHEDULE_MEMORY_TEST = '1'`) exécute `bcdedit /bootsequence {memdiag} /addfirst`. Le diagnostic mémoire Windows tournera au prochain démarrage. Il faut une session administrateur. Sans l'option, le script ne fait que lire les résultats déjà présents.

```powershell
powershell -File .\sante.ps1 Complete -Deep -ScheduleMemoryTest
```

Avec le lanceur :

```powershell
$env:SANTE_PASSE = 'Complete'
$env:SANTE_DEEP = '1'
$env:SANTE_SCHEDULE_MEMORY_TEST = '1'
irm https://raw.githubusercontent.com/eraldinho/sante-pc/v2.0.0/go.ps1 | iex
```

Chaque collecte est dans un try/catch. Le délai est de 12 s en passe rapide et de 20 s en passe complète. `Get-ComputerInfo`, DISM, `sfc` et `powercfg` ont un délai propre, plus long. Un outil qui ne répond pas devient `skipped` ; le reste du rapport continue. PowerShell 5.1 et 7 sont visés.

Sans administrateur, un avertissement s'affiche et la collecte continue. DISM, une partie de SMART, BitLocker, SMBv1 ou la programmation mémoire peuvent alors être `skipped`.

Le nom d'ordinateur, le nom d'utilisateur, le numéro de série, l'UUID et toute clé BitLocker restent hors du JSON. Le rapport de batterie XML est lu pour les capacités et les cycles, pas pour le nom du PC ni le numéro de série de la batterie. Les profils Wi-Fi ne sont pas lus avec leur clé.

La taille du JSON est ramenée sous 240 Ko (brut retiré, puis liste de logiciels raccourcie) pour la limite actuelle de 256 Ko de l'ingestion.

## Limites

- La console en production valide encore une liste fermée de clés et traite `schemaVersion` 2 comme le rapport matériel (`pass` = `Materiel`). Tant que `ingestReport` n'accepte pas `sections` sur une passe `Rapide` ou `Complete`, l'envoi peut répondre 400. Le fichier local reste le rapport complet.
- `Win32_VideoController.AdapterRAM` est un entier 32 bits : au-dessus d'environ 4 Go la mémoire graphique est omise.
- Beaucoup de PC n'exposent aucune zone ACPI. L'absence de sonde n'est pas un défaut, et ce n'est pas la température du processeur ni du circuit graphique.
- Les compteurs de performance sont un instantané, pas un test de charge.
- `-ScheduleMemoryTest` arme le prochain démarrage. Il ne lance pas le test tout de suite.
- `-Deep` est le seul mode qui répare des fichiers (`sfc /scannow`). DISM CheckHealth ne répare pas.
- Un rapport sans trace n'innocente pas le matériel.

## Hors périmètre

- Pas de `RestoreHealth`, pas de `Repair-AppxPackage`, pas de réinitialisation de Windows Update. `sfc /scannow` uniquement avec `-Deep`.
- Pas de test de charge CPU ou GPU. Le diagnostic mémoire ne tourne que s'il est programmé explicitement, au démarrage suivant.
- Pas de lecture des températures réelles du Core Ultra ou de l'Arc : seulement les sondes exposées par Windows.
- Le contrôle historique `Pilotes` ne juge pas une date ancienne sans appareil en défaut. La section `gpu` signale un pilote de plus de 18 mois.
- Un paquet `Superseded` n'est pas un défaut.
- Un rapport sans trace n'innocente pas le matériel.

## Fichiers

`tools/update-hash.ps1` recalcule `sante.ps1.sha256` après une modification de `sante.ps1`. `.gitattributes` fige les octets de `sante.ps1`, de `go.ps1` et de l'empreinte (`-text`), pour que l'empreinte publiée reste celle des octets servis.

L'analyse statique échoue sur toute erreur ou tout avertissement, sauf trois règles déjà tenues par le script publié : `Write-Host` pour la console, les noms historiques au pluriel, et `ShouldProcess` sur les constructeurs d'objets qui ne modifient pas le système.
