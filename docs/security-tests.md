# Démonstrations des contrôles bloquants

Les scénarios sont indépendants et conçus pour ne laisser aucun code vulnérable dans l'application finale. Dans Jenkins, choisir un paramètre `SECURITY_DEMO` avant de lancer le job. Le stage **Prepare security demonstration** génère la fixture après le checkout, la démo Trivy cible uniquement une image ancienne, et toute démo rend Docker Publish inéligible. Le `post` du pipeline nettoie les fixtures source. La section finale distingue les scans exécutés localement du pipeline Jenkins, qui reste à connecter à un serveur/agent.

Prérequis : job Jenkins connecté au dépôt, agent Linux configuré, scanners et Docker opérationnels. Pour les tests locaux, Bash/WSL/Git Bash et soit les binaires scanners installés, soit Docker Engine accessible (les scripts basculent automatiquement sur les images scanner versionnées).

## 1 — Secret fictif : GitLeaks

Un marqueur synthétique au format `DEMO_FAKE_SECRET_` suivi de 32 caractères hexadécimaux est défini comme règle dédiée dans `.gitleaks.toml`. Ce n'est ni un token valide ni un credential réel.

Test local :

```bash
bash scripts/security-test.sh test-gitleaks
```

Le script crée `security-test-secret.txt`, exécute le scan des fichiers et vérifie que GitLeaks renvoie un code non nul. Pour la démonstration Jenkins, sélectionner `SECURITY_DEMO=gitleaks` et démarrer le build. Jenkins crée le fichier après le checkout ; le stage GitLeaks échoue, puis les stages Semgrep, Docker Build, Trivy et Docker Publish sont ignorés. Les findings GitLeaks sont expurgés dans les rapports.

Nettoyage local : `bash scripts/cleanup.sh`. Jenkins nettoie les fixtures dans son bloc `post` même quand le stage échoue.

## 2 — Code Java risqué : Semgrep

Le fichier temporaire `src/main/java/com/devsecops/demo/VulnerableCommand.java` appelle `Runtime.getRuntime().exec(userInput)`. La règle custom `java-dangerous-runtime-exec` de `.semgrep/rules.yaml` qualifie ce pattern en `ERROR`.

Test local :

```bash
bash scripts/security-test.sh test-semgrep
```

Le script crée la fixture, exécute le scan Java, puis vérifie qu'un résultat non nul est bien remonté. Pour Jenkins, sélectionner `SECURITY_DEMO=semgrep`. Le stage de préparation écrit le fichier après checkout ; GitLeaks ne le signale pas, puis Semgrep identifie l'appel dangereux. `--severity ERROR --error` fait échouer le stage avant Docker Build et Docker Publish. Le pipeline nettoie la fixture au `post`.

Nettoyage local : `bash scripts/cleanup.sh`.

## 3 — Image ancienne : Trivy

La démonstration utilise `python:3.8.0-slim-buster`, distincte de l'image applicative construite sur Java 21. Trivy ne scanne cette image qu'en mode explicite de démonstration.

Test local :

```bash
bash scripts/security-test.sh test-trivy
```

Pour Jenkins, sélectionner `SECURITY_DEMO=trivy`. Le pipeline construit toujours l'image application normale après réussite des scans source, puis tire/scanne l'image Python ancienne au stage Trivy. En présence de findings HIGH/CRITICAL, Trivy fait échouer ce stage et Docker Publish est ignoré. La condition de publication interdit également tout push si le paramètre n'est pas `none`, même si l'image démo n'avait temporairement aucun finding bloquant.

L'ancienne image est une dépendance externe mutable et les CVE évoluent. Vérifier le rapport JSON/texte et consigner le résultat vraiment observé. Ne pas remplacer ni publier l'image applicative.

Nettoyage de l'image téléchargée (optionnel) :

```bash
docker image rm python:3.8.0-slim-buster
```

## Consigner les observations

Pour chaque nouvel essai, noter le paramètre choisi, le numéro de build, le commit, la version de l'outil, le stage en échec, le rapport généré et l'état Docker Publish. Ne pas inclure de vrai secret ni présenter un résultat attendu comme un résultat observé.

## Résultats effectivement observés dans cet environnement

Exécution locale le 30/12/2026 avec GitLeaks 8.30.1, Semgrep 1.190.0 et Trivy 0.77.0 dans leurs images Docker versionnées (pas d'installation globale des scanners) :

| Contrôle | Résultat observé |
|---|---|
| GitLeaks sur l'arbre de travail normal | Aucun finding. |
| GitLeaks sur l'historique | 0 commit scanné : le dépôt local vient d'être initialisé et n'a pas encore de commit. Un clone GitHub avec historique alimentera ce contrôle. |
| Fixture GitLeaks | Un finding ; le scan a renvoyé le code 1 attendu. |
| Semgrep sur l'application normale | 0 finding bloquant ; 2 fichiers Java scannés. |
| Fixture Semgrep | 1 finding `java-dangerous-runtime-exec` de sévérité `ERROR` ; code 1 attendu. |
| Image ancienne Trivy | 27 CRITICAL et 109 HIGH dans le tableau Trivy ; le scan renvoie le code 1 attendu. |
| Image applicative Java 21 Trivy | Le rapport JSON a 10 CRITICAL et 28 HIGH après le passage à Java 21. Le pipeline normal doit donc échouer à Trivy et ne pas publier. |

Les trois commandes de scan local des fixtures ont été exécutées et les fixtures source ont été supprimées ensuite. Docker Compose a aussi été lancé : l'API a renvoyé `{"status":"UP"}` et le conteneur est passé `healthy`. Les tests JUnit (4 au total) et le build multi-stage passent. Un job Jenkins a été déclenché, mais les premières tentatives se sont arrêtées avant les stages de sécurité à cause de la configuration JDK/Maven. Le Maven Wrapper et les 4 tests ont depuis été vérifiés dans le conteneur Jenkins avec Java 21. Le `Jenkinsfile` actualisé doit encore être poussé manuellement vers GitHub puis relancé ; aucun push Docker Hub n'a eu lieu. Le blocage Trivy sur l'image applicative est un finding réel de la base CVE utilisée, pas un test simulé ; les dépendances concernées doivent être remédiées avant toute publication.
