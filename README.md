# Sécurisation d'une livraison logicielle avec DevSecOps

Projet académique réalisé à deux : une API REST Spring Boot volontairement minimale est livrée par un pipeline Jenkins où les contrôles de sécurité sont des **portes bloquantes**, et non de simples rapports.

## Problématique et objectifs

Une compilation et des tests fonctionnels réussis ne garantissent pas qu'un artefact puisse être livré sans danger. Le pipeline détecte les secrets, les pratiques Java à risque et les CVE présentes dans l'image ; un contrôle en échec arrête le pipeline avant toute publication Docker Hub.

Objectifs : automatiser build et tests, produire des rapports auditables, faire respecter un seuil de sécurité explicite et illustrer trois blocages reproductibles sans laisser de code vulnérable dans l'application finale.

## Architecture

```mermaid
flowchart LR
    DEV[Développeurs] -->|push / pull request| GH[GitHub]
    GH -->|webhook| J[Jenkins, agent Linux JDK 21]
    J --> B[Checkout, Maven build et tests]
    B --> GL[GitLeaks : fichiers + historique]
    GL --> SG[Semgrep : Java, Spring et règles locales]
    SG --> DB[Build image Docker]
    DB --> TV[Trivy : CVE HIGH / CRITICAL]
    TV -->|tous les contrôles réussis| PUB[Docker Hub optionnel]
    GL -. finding .-> STOP[Échec, pas de publication]
    SG -. finding .-> STOP
    TV -. CVE bloquante .-> STOP
    DB --> APP[API Spring Boot :8080]
```

Voir [docs/architecture.md](docs/architecture.md), [docs/pipeline.md](docs/pipeline.md) et [docs/installation.md](docs/installation.md).

## Technologies et versions

| Technologie | Version / choix |
|---|---|
| Java | 21 (JDK 21 pour compilation, exécution et agent Jenkins) |
| Spring Boot | 3.5.16, version stable officiellement compatible Java 17 à 25 ; projet ciblé sur Java 21 |
| Maven | 3.9.16 via Maven Wrapper 3.4.0 |
| Tests | JUnit Jupiter 5.12.2 (JUnit 5) |
| Jenkins | Pipeline déclaratif ; Built-In Node Docker, JDK Tool 21 et scanners conteneurisés |
| GitLeaks | 8.30.1 |
| Semgrep CLI | 1.190.0 |
| Trivy | 0.77.0 |
| Docker | Docker Engine / Docker Desktop, Compose v2 |

Compatibilité Java de Spring Boot et versions Maven confirmées par les documentations/dépôts officiels ; versions des scanners issues des releases stables consultées le 30/12/2026. Voir [docs/installation.md](docs/installation.md) pour les sources et l'installation.

## Prérequis

- JDK 21 (le Maven Wrapper ne nécessite pas une installation globale de Maven ; sous Linux, faire `chmod +x mvnw` si le bit exécutable n'a pas été conservé).
- Docker Desktop ou Docker Engine avec Compose v2 pour les images/Compose.
- Git.
- GitLeaks, Semgrep et Trivy pour les scans locaux ; avec Docker Engine disponible, les scripts lancent automatiquement leurs images versionnées si les binaires locaux manquent. Pour Jenkins, les binaires doivent être installés sur l'agent.
- Bash sous Linux, WSL ou Git Bash pour les scripts `scripts/*.sh`.

Vérifier les versions :

```bash
java -version
./mvnw -version
mvn -version      # facultatif : Maven système
```

PowerShell : `java -version`, `./mvnw.cmd -version`.

## Lancer l'application

Compilation et tests :

```bash
./mvnw -B clean verify
```

Windows PowerShell :

```powershell
./mvnw.cmd -B clean verify
```

Exécution directe :

```bash
./mvnw spring-boot:run
```

Puis tester `http://localhost:8080/api/hello` et `http://localhost:8080/api/health`. Réponses JSON, respectivement `{"message":"Bienvenue dans l'API DevSecOps !"}` et `{"status":"UP"}`.

Avec Docker Compose :

```bash
docker compose build
docker compose up -d
docker compose ps
docker compose logs -f
docker compose down
```

L'image compile avec JDK 21, n'embarque que le JAR au runtime et s'exécute sous UID non-root. Le conteneur n'a pas de privilèges/capacités supplémentaires et son endpoint `/api/health` sert au healthcheck.

## Pipeline et contrôles de sécurité

Ordre : checkout → compilation → tests JUnit → GitLeaks → Semgrep → build Docker → Trivy → publication Docker Hub optionnelle. Un échec interrompt le flux avant la publication. Le push est désactivé par défaut (`PUSH_IMAGE=false`) et exige un identifiant de credentials Jenkins configuré.

Sur Jenkins dans Docker, le `Jenkinsfile` utilise l'installation Jenkins `jdk-21` pour Maven, inspecte le conteneur Jenkins nommé `jenkins` pour détecter le volume `JENKINS_HOME`, puis exécute GitLeaks, Semgrep et Trivy dans leurs images Docker épinglées. Les CLIs scanners ne doivent donc pas être installés dans le contrôleur ; le Docker CLI/Engine doit être accessible depuis le Built-In Node.

- **GitLeaks** : scanne le répertoire de travail (y compris les fichiers non commités) et l'historique Git ; marqueur de démonstration configuré dans `.gitleaks.toml`.
- **Semgrep** : pack communautaire `p/java` plus règles projet Java/Spring dans `.semgrep/rules.yaml` (exécution de commandes, SQL dynamique, CORS permissif et `@RequestBody` sans validation). Les findings `ERROR` sont bloquants.
- **Trivy** : scan de l'image construite ; les sévérités `HIGH` et `CRITICAL` sont bloquantes, sans `ignore-unfixed`.

Les rapports sont créés sous `reports/`, publiés comme artefacts Jenkins (et les tests comme résultats JUnit). Exécution indépendante :

```bash
bash scripts/security-scan.sh gitleaks
bash scripts/security-scan.sh semgrep
bash scripts/security-scan.sh trivy devsecops-app:local
```

`security-scan.sh all` lance les trois scans (l'image locale doit exister). Installer d'abord les outils si nécessaire ; commandes officielles dans `docs/installation.md`.

## Démonstrations de blocage

Scénarios décrits en détail dans [docs/security-tests.md](docs/security-tests.md). Pour tester dans Jenkins, lancer le job manuellement avec le paramètre `SECURITY_DEMO` égal à `gitleaks`, `semgrep` ou `trivy`. Jenkins crée la fixture après le checkout ; elle n'a pas besoin d'être committée. Chaque démonstration doit échouer dans le stage visé et la publication est désactivée pour tout scénario de démonstration.

Tests locaux des deux scanners source (fixtures éphémères) et de Trivy :

```bash
bash scripts/security-test.sh test-gitleaks
bash scripts/cleanup.sh
bash scripts/security-test.sh test-semgrep
bash scripts/cleanup.sh
bash scripts/security-test.sh test-trivy
```

Les fixtures source ne sont pas présentes dans l'état normal du workspace. La démonstration Trivy utilise une image ancienne distincte de l'image applicative ; elle a été exécutée ici et le rapport texte a relevé 27 CRITICAL et 109 HIGH. Les versions du rapport changent avec la base CVE du jour ; voir les observations horodatées dans [docs/security-tests.md](docs/security-tests.md).

## Résultats observés et limites

Validations réellement faites dans cet environnement : 4 tests JUnit réussis sous JDK 21 (et sous le JDK local) ; scans de base GitLeaks et Semgrep sans finding bloquant ; les fixtures de démonstration ont bien été détectées. Le scan Trivy 0.77.0 de l'image Java 21 a relevé 28 HIGH et 10 CRITICAL dans ses résultats JSON. En conséquence, le pipeline normal est actuellement conçu pour échouer à Trivy et **bloquer la publication** jusqu'à la mise à jour/remédiation des dépendances concernées. Ces vulnérabilités ne sont pas ignorées. Les rapports générés sont sous `reports/` (répertoire local ignoré par Git). Le pipeline Jenkins a été déclenché, mais les premières exécutions se sont arrêtées avant les contrôles (configuration JDK/Maven). Le Maven Wrapper et les 4 tests ont depuis été vérifiés dans le conteneur Jenkins avec Java 21 ; le `Jenkinsfile` actualisé qui conteneurise les scanners doit encore être envoyé au dépôt et relancé.

Un scan statique n'est pas une preuve d'absence de vulnérabilité. Les règles et bases CVE évoluent, les règles communautaires peuvent produire des faux positifs, et le scan Trivy porte sur l'image construite, pas sur un audit complet du comportement à l'exécution. Les scans d'images anciennes dépendent du maintien de leurs métadonnées de vulnérabilité.

## Perspectives

- Ajouter une politique de revue des findings et un mécanisme documenté d'exception avec propriétaire et date d'expiration.
- Produire et archiver un SBOM, puis effectuer des scans de dépendances réguliers.
- Ajouter des contrôles de qualité et des tests de contrat sans relâcher les seuils de sécurité.

## Répartition possible du travail à deux

- Étudiant·e A : API Spring Boot, tests, Maven et Docker.
- Étudiant·e B : pipeline Jenkins, configuration des scanners et démonstrations.
- Revue croisée : documentation, validation des blocages et préparation de la présentation.

Aucun push GitHub ni push Docker Hub n'a lieu automatiquement depuis les commandes locales ci-dessus.
