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

Exécutions locales les 30/12/2026 avec GitLeaks 8.30.1, Semgrep 1.190.0 et Trivy 0.77.0 dans leurs images Docker versionnées (pas d'installation globale des scanners) :

| Contrôle | Résultat observé |
|---|---|
| GitLeaks sur l'arbre de travail normal | Aucun finding. |
| GitLeaks sur l'historique | Historique Git scanné, aucun finding. |
| Fixture GitLeaks | Un finding ; le scan a renvoyé le code 1 attendu. |
| Semgrep sur l'application normale | 0 finding bloquant ; 2 fichiers Java scannés. |
| Fixture Semgrep | 1 finding `java-dangerous-runtime-exec` de sévérité `ERROR` ; code 1 attendu. |
| Image ancienne Trivy | 27 CRITICAL et 109 HIGH dans le tableau Trivy ; le scan renvoie le code 1 attendu. |
| Image applicative Java 21 avant remédiation | 10 CRITICAL et 28 HIGH dans le rapport JSON local ; le build Jenkins n°9 a relevé 27 HIGH et 10 CRITICAL et a échoué à Trivy, bloquant Docker Publish. |
| Image applicative Java 21 après remédiation | 0 HIGH et 0 CRITICAL avec Trivy 0.77.0 ; code de sortie 0. |

Remédiation appliquée : Spring Boot 4.2.1 (Spring Framework 7.1.1, Tomcat 11.0.30, Jackson 3.1.9) à la place de Spring Boot 3.5.16, et `apk upgrade --no-cache` dans l'image runtime Alpine 3.24.4. Les seuils et règles de sécurité n'ont pas été modifiés. Aucune exclusion de vulnérabilité n'a été ajoutée.

Les trois démonstrations ont été rejouées localement après remédiation : chaque fixture déclenche le blocage attendu (code 1), puis les fixtures source ont été supprimées. Les 4 tests JUnit passent sous Java 21 dans `maven:3.9.16-eclipse-temurin-21` (et sous le JDK local), le build multi-stage produit une image qui démarre sous l'utilisateur `10001:10001` et répond `{"status":"UP"}` sur `/api/health` ainsi que le message attendu sur `/api/hello` ; Docker Compose passe `healthy`. GitLeaks et Semgrep ne remontent aucun finding bloquant sur l'état normal, et Trivy ne relève aucune CVE HIGH/CRITICAL sur l'image applicative. Le pipeline Jenkins avait exécuté tous les stages jusqu'à Trivy au build n°9 sur le commit `977d9c6` ; l'échec Trivy portait sur les vulnérabilités réelles de l'ancienne image. Les changements de remédiation sont locaux et doivent être poussés vers GitHub par le propriétaire, puis un nouveau build Jenkins doit confirmer le pipeline complet. Aucun push Docker Hub n'a eu lieu.
