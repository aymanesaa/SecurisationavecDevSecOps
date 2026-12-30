# Architecture

## Vue générale

Le dépôt contient une petite API Spring Boot et les éléments de sa chaîne de livraison sécurisée. Jenkins s'exécute ici sur son Built-In Node Linux avec JDK Tool 21 et Docker CLI/Engine. Le `Jenkinsfile` partage le volume nommé `JENKINS_HOME` avec les conteneurs GitLeaks, Semgrep et Trivy ; les CLIs scanners ne sont pas requis dans le contrôleur. GitHub transmet les changements à Jenkins par webhook ; il ne s'agit pas d'un déploiement automatique en production.

```mermaid
flowchart TD
    C[Contributeurs] -->|commit / PR| R[GitHub : dépôt]
    R -->|webhook signé / HTTPS| J[Jenkins Controller]
    J --> A[Built-In Node Linux + Docker]
    A --> CO[Checkout : branche + SHA]
    CO --> MV[Maven Wrapper via Jenkins JDK Tool 21]
    MV --> UT[JUnit 5 : unitaires + intégration]
    UT --> GL[GitLeaks en conteneur : arbre + historique]
    GL --> SM[Semgrep en conteneur : Java/Spring + règles locales]
    SM --> DB[Docker multi-stage : compilation + runtime JRE 21]
    DB --> TR[Trivy : image, sévérités HIGH/CRITICAL]
    TR -->|tous les contrôles réussissent| DH[Docker Hub, optionnel]
    GL -. secret .-> X[Build échoué, pas de push]
    SM -. finding bloquant .-> X
    TR -. CVE HIGH/CRITICAL .-> X
    DB --> API[API REST conteneurisée :8080]
```

## Composants

- `src/main`: API REST sans stockage ni secret. `/api/hello` et `/api/health` renvoient des objets JSON.
- `src/test`: tests unitaires du contrôleur et tests d'intégration HTTP (serveur Spring Boot démarré sur un port aléatoire, client Java `HttpClient`).
- `pom.xml`, `mvnw*`, `.mvn/wrapper`: versions du framework, niveau bytecode 21 et distribution Maven reproductible.
- `Dockerfile`: compilation Maven/JDK 21 puis runtime `eclipse-temurin:21-jre-alpine` avec `apk upgrade --no-cache` ; utilisateur UID 10001, JAR seul copié.
- `compose.yaml`: exposition locale de 8080, healthcheck, système de fichiers en lecture seule, capacités retirées et `no-new-privileges`.
- `.gitleaks.toml`, `.semgrep/rules.yaml`: paramètres/règles spécifiques au dépôt.
- `scripts/`: scans et scénarios de détection à la demande.
- `Jenkinsfile`: portes de sécurité et publication conditionnelle.
- `reports/`: rapports JSON et texte générés ; les rapports ne sont pas committés.

## Flux et conditions de livraison

1. Un push ou une pull request déclenche le job Jenkins.
2. Jenkins checkout le SHA, construit et teste avec Java 21.
3. GitLeaks scanne le répertoire de travail et l'historique Git ; un secret détecté arrête le build.
4. Semgrep exécute les packs Java/Spring et les règles locales ; un finding ERROR arrête le build.
5. Docker ne construit l'image qu'après les contrôles source.
6. Trivy scanne l'image ; toute CVE HIGH ou CRITICAL empêche la suite.
7. Docker Hub n'est contacté qu'avec `PUSH_IMAGE=true`, namespace valide et credentials Jenkins configurés. Le défaut est `false`.
8. Les rapports sont archivés et les résultats JUnit publiés même en cas d'échec (si générés).

Le socket Docker ne doit pas être monté dans un contrôleur Jenkins exposé. Il donne à son utilisateur des droits proches de root sur l'hôte. Utiliser un agent dédié et contrôlé, ou une intégration Docker distant/TLS gérée par l'organisation ; ne pas activer `--privileged` comme solution par défaut.
