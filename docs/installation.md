# Installation et exécution

## Java 25 et Maven

Le dépôt cible Java 25 : `java.version=25`, Maven Compiler `release=25`, images de build et runtime Java 25. Spring Boot 3.5.16 annonce la compatibilité Java 17–25 dans sa documentation officielle (consultée le 30/12/2026). Cette branche est retenue pour rester sur JUnit 5, exigé par le projet, sans incompatibilité avec Spring Framework. Apache Maven 3.9.16 est lancé par Maven Wrapper 3.4.0.

Vérifier :

```bash
java -version
./mvnw -version
mvn -version  # seulement si Maven globalement installé
```

Le JDK 25 doit comprendre `javac`, `JAVA_HOME` doit pointer vers ce JDK et être cohérent avec `PATH`. Sous Linux/WSL, si le bit exécutable n'est pas préservé lors du clone, exécuter une fois `chmod +x mvnw`. Sous Windows, utiliser `./mvnw.cmd -version` depuis PowerShell ou `./mvnw -version` depuis Git Bash.

## Docker

Installer Docker Desktop sur Windows/macOS ou Docker Engine + Compose v2 sur Linux. Démarrer le moteur, puis valider :

```bash
docker version
docker compose version
docker compose build
docker compose up -d
docker compose ps
docker compose logs -f
docker compose down
```

L'API est joignable sur `http://localhost:8080`. Le build en plusieurs étapes télécharge les images Java et les dépendances Maven depuis leurs registres. L'image finale tourne sous un utilisateur non-root.

## Outils de sécurité — installation et sources

Les scripts utilisent les versions stables vérifiées au 30/12/2026. Toujours vérifier les versions actuelles au moment d'une nouvelle installation :

- GitLeaks 8.30.1 : [releases GitHub](https://github.com/gitleaks/gitleaks/releases).
- Semgrep 1.190.0 : [installation officielle](https://semgrep.dev/docs/getting-started/).
- Trivy 0.77.0 : [installation officielle](https://trivy.dev/latest/getting-started/installation/).

Exemple d'installation sur un agent Debian/Ubuntu `linux/amd64` (les sommes sont téléchargées du même dépôt officiel puis vérifiées avant extraction). Adapter les noms d'artefacts à l'architecture du serveur :

```bash
set -eu
mkdir -p "$HOME/.local/bin" "$HOME/.cache/devsecops-tools"
cd "$HOME/.cache/devsecops-tools"

# GitLeaks
GITLEAKS_VERSION=8.30.1
GITLEAKS_ASSET="gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz"
GITLEAKS_URL="https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}"
curl -fsSLO "$GITLEAKS_URL/$GITLEAKS_ASSET"
curl -fsSLO "$GITLEAKS_URL/gitleaks_${GITLEAKS_VERSION}_checksums.txt"
grep -E "[[:space:]]${GITLEAKS_ASSET}$" "gitleaks_${GITLEAKS_VERSION}_checksums.txt" | sha256sum --check -
tar -xzf "$GITLEAKS_ASSET" gitleaks
install -m 0755 gitleaks "$HOME/.local/bin/gitleaks"

# Trivy
TRIVY_VERSION=0.77.0
TRIVY_ASSET="trivy_${TRIVY_VERSION}_Linux-64bit.tar.gz"
TRIVY_URL="https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}"
curl -fsSLO "$TRIVY_URL/$TRIVY_ASSET"
curl -fsSLO "$TRIVY_URL/trivy_${TRIVY_VERSION}_checksums.txt"
grep -E "[[:space:]]${TRIVY_ASSET}$" "trivy_${TRIVY_VERSION}_checksums.txt" | sha256sum --check -
tar -xzf "$TRIVY_ASSET" trivy
install -m 0755 trivy "$HOME/.local/bin/trivy"

# Semgrep dans un environnement virtuel non global
python3 -m venv "$HOME/.venvs/semgrep"
"$HOME/.venvs/semgrep/bin/pip" install "semgrep==1.190.0"
```

Ajouter `$HOME/.local/bin` et `$HOME/.venvs/semgrep/bin` au `PATH` de l'agent Jenkins (par ex. configuration de l'agent/service), puis vérifier :

```bash
gitleaks version
gitleaks dir --help
semgrep --version
trivy --version
```

Sur Windows, les scripts `.sh` requièrent Git Bash ou WSL ; l'agent Jenkins recommandé reste Linux. Pour installer les binaires Windows officiels et vérifier le SHA-256 publié avec chaque release, exécuter dans PowerShell (les archives contiennent `gitleaks.exe`/`trivy.exe`) :

```powershell
$ErrorActionPreference = 'Stop'
$bin = Join-Path $HOME 'bin'
New-Item -ItemType Directory -Force -Path $bin | Out-Null
function Install-VerifiedReleaseZip($repository, $version, $asset, $checksumAsset, $executable) {
    $base = "https://github.com/$repository/releases/download/v$version"
    $zip = Join-Path $env:TEMP $asset
    $checksums = Join-Path $env:TEMP $checksumAsset
    Invoke-WebRequest "$base/$asset" -OutFile $zip
    Invoke-WebRequest "$base/$checksumAsset" -OutFile $checksums
    $line = (Select-String -Path $checksums -Pattern ([regex]::Escape($asset) + '$') | Select-Object -First 1).Line
    if (-not $line) { throw "Checksum absent pour $asset" }
    $expected = ($line -split '\s+')[0].ToLowerInvariant()
    $actual = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $expected) { throw "SHA-256 invalide pour $asset" }
    $destination = Join-Path $env:TEMP ([IO.Path]::GetFileNameWithoutExtension($asset))
    Expand-Archive -Path $zip -DestinationPath $destination -Force
    Copy-Item (Join-Path $destination $executable) (Join-Path $bin $executable) -Force
}
Install-VerifiedReleaseZip 'gitleaks/gitleaks' '8.30.1' 'gitleaks_8.30.1_windows_x64.zip' 'gitleaks_8.30.1_checksums.txt' 'gitleaks.exe'
Install-VerifiedReleaseZip 'aquasecurity/trivy' '0.77.0' 'trivy_0.77.0_windows-64bit.zip' 'trivy_0.77.0_checksums.txt' 'trivy.exe'
$env:Path = "$bin;$env:Path"

# Semgrep dans un environnement Python isolé (PowerShell)
$venv = Join-Path $HOME '.venvs\semgrep'
py -m venv $venv
& (Join-Path $venv 'Scripts\pip.exe') install 'semgrep==1.190.0'
```

Vérifier dans un nouveau terminal que `gitleaks version`, `semgrep --version` et `trivy --version` renvoient les versions attendues. Ne pas télécharger/exécuter un binaire depuis un miroir non approuvé.

## Scans locaux

Depuis la racine du dépôt (Bash) :

```bash
bash scripts/security-scan.sh gitleaks
bash scripts/security-scan.sh semgrep
docker compose build
bash scripts/security-scan.sh trivy devsecops-app:local
```

`bash scripts/security-scan.sh all` exécute tous les contrôles ; le mode Trivy suppose l'image `devsecops-app:local`. Les scripts préfèrent le binaire local, mais basculent automatiquement sur les images scanner versionnées si le binaire manque (Docker Engine et accès aux images requis). Le fallback Trivy exporte temporairement l'image locale en archive puis supprime cette archive. Les rapports apparaissent sous `reports/`. Chaque script s'arrête si le backend scanner est indisponible ou si un seuil échoue.

## Jenkins installé sur Windows ou Linux

1. Installer une version Jenkins LTS, maintenir Java compatible avec cette version Jenkins et installer un **JDK 25 séparé** pour le job.
2. Ajouter les plugins **Pipeline**, **Git**, **GitHub** (ou GitHub Branch Source pour multibranch), **JUnit** et **Credentials Binding**. GitHub plugin permet l'endpoint webhook ; les plugins exacts disponibles varient avec la version Jenkins.
3. Dans **Manage Jenkins → Tools**, déclarer un JDK nommé `jdk-25` pointant vers JDK 25. Dans **Manage Jenkins → Nodes**, créer de préférence un agent Linux avec le label `linux-docker-jdk25-security`.
4. Installer sur cet agent : Git, Bash, Docker CLI, GitLeaks 8.30.1, Semgrep 1.190.0, Trivy 0.77.0. Le Maven Wrapper télécharge Maven 3.9.16 au premier lancement ; l'agent a besoin d'accès réseau au dépôt Maven et au registre Trivy.
5. Autoriser l'utilisateur de service de l'agent à parler au moteur Docker selon la politique locale. Sous Linux, l'accès au groupe `docker` équivaut pratiquement à root : agent isolé et permissions contrôlées requis. Éviter de donner cet accès au contrôleur Jenkins.
6. Créer un job **Pipeline** ou **Multibranch Pipeline**, sélectionner SCM GitHub et définir le script `Jenkinsfile` du dépôt. GitHub credentials requis seulement pour un dépôt privé.
7. Créer Docker Hub credential de type `Username with password`, ID `dockerhub-devsecops`, utiliser un token d'accès dédié en mot de passe. Garder `PUSH_IMAGE=false` jusqu'à configuration explicite du namespace et des permissions.

Sous Windows natif, les étapes `sh` et les scanners n'ont pas un environnement identique à Linux ; le Jenkinsfile cible donc un agent Linux. Le controller peut être Windows, mais affecter le pipeline à un agent Linux.

## Jenkins dans Docker : accès Docker avec prudence

L'image Jenkins standard ne fournit ni JDK 25 ni outils de sécurité ni Docker client configurés. Une exécution conteneurisée nécessite de construire/maintenir une image Jenkins/agent incluant les outils, ou d'attacher un agent Linux dédié. **Ne pas supposer que Jenkins accède au Docker Engine de l'hôte.**

- Préférer un conteneur contrôleur Jenkins sans accès au socket Docker et un agent Linux séparé avec droits limités.
- Monter `/var/run/docker.sock` donne à Jenkins des privilèges très élevés sur l'hôte. Si cette option est acceptée pour une machine pédagogique isolée, monter le socket explicitement sur l'agent seulement, restreindre les utilisateurs/job, ne pas utiliser `--privileged` et ne pas exposer le contrôleur publiquement. Ce n'est pas une isolation de sécurité forte.
- Alternative : moteur distant protégé par TLS/certificats dédiés avec pare-feu/réseau contrôlé. Ne pas exposer Docker TCP sans TLS. Ne pas mettre certificats ou secrets dans l'image.
- Le `compose.yaml` de l'application ne lance pas Jenkins et n'expose pas le socket Docker.

## GitHub et webhook

1. Pousser manuellement le dépôt vers GitHub après vérification des secrets (aucun push n'est fait par ce projet).
2. Créer le job Jenkins avec l'URL Git et la branche, ou configurer Multibranch Pipeline.
3. Vérifier que Jenkins est joignable par GitHub en HTTPS ; protéger Jenkins par authentification, reverse proxy/TLS et filtrage réseau.
4. Dans GitHub **Settings → Webhooks → Add webhook**, URL `https://<jenkins>/github-webhook/`, Content type `application/json`, sélectionner push et pull request selon le job. Configurer un secret de webhook si pris en charge et le valider côté Jenkins ; ne pas le placer dans Git.
5. Activer la détection webhook dans le job et tester avec un changement inoffensif. Pour Jenkins derrière NAT/firewall, l'endpoint doit être accessible ou utiliser un mécanisme de polling autorisé.

Ne jamais publier Docker Hub ni pousser vers GitHub sans approbation explicite du propriétaire.
