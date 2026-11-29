# Santé PC 2.0.0
# Télécharge sante.ps1 v2.0.0, vérifie l'empreinte figée, puis exécute.
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072
$u = 'https://raw.githubusercontent.com/eraldinho/sante-pc/v2.0.0/sante.ps1'
$attendu = 'AE8523824998E004815EFBC1703CB9CC5C83636F16521137D5BDDB9F39464205'
$bytes = (New-Object Net.WebClient).DownloadData($u)
$obtenu = (Get-FileHash -InputStream ([IO.MemoryStream]::new($bytes)) -Algorithm SHA256).Hash
if ($obtenu -ne $attendu) { throw "Empreinte inattendue" }
iex ([Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF))
