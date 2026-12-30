# Pipeline Jenkins

Le pipeline déclaratif du `Jenkinsfile` s'exécute sur l'agent étiqueté `linux-docker-jdk25-security`. Cet agent doit fournir Bash, Git, JDK 25, Docker CLI connecté à un moteur autorisé, Maven Wrapper (via Java), GitLeaks, Semgrep et Trivy. Le contrôleur Jenkins n'a pas besoin d'accéder au daemon Docker.

## Stages et portes

| Stage | Actions | Condition de passage |
|---|---|---|
| Checkout | `checkout scm`, branche et SHA, versions Java/Maven | checkout valide, JDK 25 visible |
| Build | `./mvnw clean compile` | compilation réussie |
| Unit and integration tests | `./mvnw test`, JUnit/Surefire | tous les tests passent ; rapport publié |
| Prepare security demonstration | `SECURITY_DEMO=gitleaks` ou `semgrep` : création de la fixture après checkout | aucun fichier vulnérable n'est présent en mode normal |
| GitLeaks scan | fichiers présents + historique, configuration du dépôt, rapports JSON | aucun secret ; toute détection bloque |
| Semgrep SAST | pack communautaire `p/java` et règles locales Java/Spring | aucun finding `ERROR` |
| Docker build | build multi-stage ; tag local versionné `${BUILD_NUMBER}` | étapes précédentes réussies |
| Trivy image scan | JSON + table, sévérités HIGH et CRITICAL ; en `SECURITY_DEMO=trivy`, scan séparé de `python:3.8.0-slim-buster` | aucune CVE HIGH/CRITICAL ; pas d'exclusion unfixed |
| Docker publish | login `--password-stdin`, tag versionné | stages précédents réussis, `PUSH_IMAGE=true`, namespace/credentials valides |

Une défaillance source arrête avant le build Docker ; une défaillance Trivy intervient après le build de l'image mais avant Docker Hub. Aucun push n'est activé implicitement.

## Variables à configurer

Le paramètre `PUSH_IMAGE` est faux par défaut. Pour publier : définir `DOCKERHUB_NAMESPACE`, configurer le credential Jenkins `dockerhub-devsecops` de type **Username with password** (mot de passe = token Docker Hub à portée limitée), puis cocher `PUSH_IMAGE` dans le job. Le paramètre `SECURITY_DEMO` doit rester `none`. Le token n'est ni stocké dans le Jenkinsfile ni passé en argument de commande ; le login utilise `--password-stdin`.

Ne pas exposer le secret dans les logs, définir les permissions Jenkins minimales et faire logout après usage. Pour un job de démonstration sans credentials, laisser le push désactivé.

## Rapports et nettoyage

- `target/surefire-reports/*.xml` : publiés via le plugin JUnit.
- `reports/gitleaks-dir.json`, `reports/gitleaks-git.json`, `reports/semgrep.json`, `reports/trivy-image.json`, `reports/trivy-image.txt` : archivés comme artefacts.
- Le bloc `post` affiche le résultat final, archive les rapports, fait un logout best effort, supprime l'image applicative du build (et l'image de démonstration Trivy si téléchargée), nettoie les fixtures et supprime le workspace Jenkins.

Les outils doivent être installés et leurs versions maintenues par l'administrateur de l'agent. Le pipeline affiche les versions configurées dans ses variables ; adapter ces versions après validation des releases.
