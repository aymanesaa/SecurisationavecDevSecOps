# Pipeline Jenkins

Le pipeline déclaratif utilise `agent any` et s'exécute sur le Built-In Node lorsque c'est le seul nœud Jenkins disponible. Il demande un JDK Tool nommé `jdk-21` pour Maven et inspecte le conteneur `jenkins` pour repérer le volume nommé monté sur `/var/jenkins_home`, afin de partager le workspace avec les conteneurs scanner. Si le conteneur Jenkins porte un autre nom, modifier `JENKINS_CONTAINER_NAME` dans le `Jenkinsfile`. Dans ce mode, GitLeaks, Semgrep et Trivy sont lancés depuis leurs images versionnées, donc leurs CLI n'ont pas à être installées dans le conteneur Jenkins. Le nœud doit avoir Git, Bash, Docker CLI/Engine accessible, le JDK Tool 21, un volume Jenkins nommé et l'accès réseau à Maven Central et aux images scanner.

Si aucun volume Docker `JENKINS_HOME` n'est détecté, le Jenkinsfile utilise les CLI scanners installées sur le nœud au lieu de leurs conteneurs.

## Stages et portes

| Stage | Actions | Condition de passage |
|---|---|---|
| Checkout | `checkout scm`, branche et SHA ; détection du volume Jenkins partagé | checkout valide ; JDK Tool `jdk-21` disponible |
| Build | Maven Wrapper avec le JDK Tool 21 | compilation réussie |
| Unit and integration tests | Maven Wrapper, JUnit/Surefire avec JDK 21 | tous les tests passent ; rapport publié |
| Prepare security demonstration | `SECURITY_DEMO=gitleaks` ou `semgrep` : création de la fixture après checkout | aucun fichier vulnérable n'est présent en mode normal |
| GitLeaks scan | image `zricethezav/gitleaks:v8.30.1` (ou CLI native), fichiers présents + historique | aucun secret ; toute détection bloque |
| Semgrep SAST | image `semgrep/semgrep:1.190.0` (ou CLI native), pack `p/java` et règles locales | aucun finding `ERROR` |
| Docker build | build multi-stage ; tag local versionné `${BUILD_NUMBER}` | étapes précédentes réussies |
| Trivy image scan | image `aquasec/trivy:0.77.0` en Docker mode ; archive de l'image construite, JSON + tableau, HIGH/CRITICAL ; en `SECURITY_DEMO=trivy`, image Python ancienne | aucune CVE HIGH/CRITICAL ; pas d'exclusion unfixed |
| Docker publish | login `--password-stdin`, tag versionné | stages précédents réussis, `PUSH_IMAGE=true`, namespace/credentials valides |

Une défaillance source arrête avant le build Docker ; une défaillance Trivy intervient après le build de l'image mais avant Docker Hub. Aucun push n'est activé implicitement.

## Variables à configurer

Le paramètre `PUSH_IMAGE` est faux par défaut. Pour publier : définir `DOCKERHUB_NAMESPACE`, configurer le credential Jenkins `dockerhub-devsecops` de type **Username with password** (mot de passe = token Docker Hub à portée limitée), puis cocher `PUSH_IMAGE` dans le job. Le paramètre `SECURITY_DEMO` doit rester `none`. Le token n'est ni stocké dans le Jenkinsfile ni passé en argument de commande ; le login utilise `--password-stdin`.

Ne pas exposer le secret dans les logs, définir les permissions Jenkins minimales et faire logout après usage. Pour un job de démonstration sans credentials, laisser le push désactivé.

## Rapports et nettoyage

- `target/surefire-reports/*.xml` : publiés via le plugin JUnit.
- `reports/gitleaks-dir.json`, `reports/gitleaks-git.json`, `reports/semgrep.json`, `reports/trivy-image.json`, `reports/trivy-image.txt` : archivés comme artefacts.
- Le bloc `post` affiche le résultat final, archive les rapports, fait un logout best effort, supprime l'image applicative du build (et l'image de démonstration Trivy si téléchargée), nettoie les fixtures et supprime le workspace Jenkins.

En mode Docker, les versions scanner sont épinglées dans `Jenkinsfile` et Docker les télécharge au premier usage ; en mode natif, les CLI doivent être sur le `PATH`. Après une mise à jour de version, valider les images/releases et les règles avant de modifier ces tags.
