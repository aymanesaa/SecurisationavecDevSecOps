pipeline {
    agent { label 'linux-docker-jdk25-security' }

    parameters {
        booleanParam(name: 'PUSH_IMAGE', defaultValue: false, description: 'Autoriser explicitement le push Docker Hub après réussite de tous les scans')
        string(name: 'DOCKERHUB_NAMESPACE', defaultValue: '', description: 'Namespace Docker Hub (laisser vide pour désactiver la publication)')
        choice(name: 'SECURITY_DEMO', choices: ['none', 'gitleaks', 'semgrep', 'trivy'], description: 'Scénario de démonstration isolé ; toute démo désactive la publication')
    }

    options {
        timestamps()
        timeout(time: 45, unit: 'MINUTES')
        disableConcurrentBuilds()
        buildDiscarder(logRotator(numToKeepStr: '20'))
    }

    tools {
        // Déclarer JDK 25 dans Manage Jenkins > Tools avec exactement ce nom.
        jdk 'jdk-25'
    }

    environment {
        IMAGE_NAME = 'devsecops-app'
        IMAGE_TAG = "${BUILD_NUMBER}"
        DOCKERHUB_CREDENTIALS_ID = 'dockerhub-devsecops'
        // Valeurs alignées sur les releases stables vérifiées ; outils préinstallés sur l'agent.
        GITLEAKS_VERSION = '8.30.1'
        SEMGREP_VERSION = '1.190.0'
        TRIVY_VERSION = '0.77.0'
    }

    stages {
        stage('Checkout') {
            steps {
                checkout scm
                sh '''
                    echo "Branche : ${BRANCH_NAME:-$(git branch --show-current)}"
                    echo "Commit  : $(git rev-parse HEAD)"
                    java -version
                    chmod +x mvnw
                    ./mvnw -version
                '''
            }
        }

        stage('Build') {
            steps {
                sh './mvnw -B -ntp clean compile'
            }
        }

        stage('Unit and integration tests') {
            steps {
                sh './mvnw -B -ntp test'
            }
            post {
                always {
                    junit testResults: 'target/surefire-reports/*.xml', allowEmptyResults: false
                }
            }
        }

        stage('Prepare security demonstration') {
            when { expression { params.SECURITY_DEMO in ['gitleaks', 'semgrep'] } }
            steps {
                script {
                    if (params.SECURITY_DEMO == 'gitleaks') {
                        sh 'bash scripts/security-test.sh prepare-gitleaks'
                    } else if (params.SECURITY_DEMO == 'semgrep') {
                        sh 'bash scripts/security-test.sh prepare-semgrep'
                    }
                }
            }
        }

        stage('GitLeaks scan') {
            steps {
                sh '''
                    mkdir -p reports
                    gitleaks version
                    # Fichiers présents (y compris non commités) et historique Git sont scannés.
                    gitleaks dir . --config .gitleaks.toml --report-format json \
                        --report-path reports/gitleaks-dir.json --redact
                    gitleaks git . --config .gitleaks.toml --report-format json \
                        --report-path reports/gitleaks-git.json --redact
                '''
            }
        }

        stage('Semgrep SAST') {
            steps {
                sh '''
                    mkdir -p reports
                    semgrep --version
                    semgrep scan --config p/java --config .semgrep/rules.yaml --no-git-ignore \
                        --severity ERROR --error --json --output reports/semgrep.json \
                        src/main/java
                '''
            }
        }

        stage('Docker build') {
            steps {
                sh '''
                    docker build --pull -t ${IMAGE_NAME}:${IMAGE_TAG} .
                '''
            }
        }

        stage('Trivy image scan') {
            steps {
                sh '''
                    mkdir -p reports
                    trivy --version
                    if [ "$SECURITY_DEMO" = "trivy" ]; then
                        scan_image='python:3.8.0-slim-buster'
                        docker pull "$scan_image"
                        echo "Démonstration Trivy : scan isolé de $scan_image (publication désactivée)."
                    else
                        scan_image="${IMAGE_NAME}:${IMAGE_TAG}"
                    fi
                    set +e
                    trivy image --severity HIGH,CRITICAL --format json \
                        --output reports/trivy-image.json --exit-code 1 "$scan_image"
                    scan_status=$?
                    set -e
                    trivy image --severity HIGH,CRITICAL --format table \
                        --output reports/trivy-image.txt "$scan_image"
                    cat reports/trivy-image.txt
                    exit "$scan_status"
                '''
            }
        }

        stage('Docker publish') {
            when {
                allOf {
                    expression { params.PUSH_IMAGE }
                    expression { params.DOCKERHUB_NAMESPACE?.trim() }
                    expression { params.SECURITY_DEMO == 'none' }
                    expression { return !currentBuild.currentResult || currentBuild.currentResult == 'SUCCESS' }
                }
            }
            steps {
                withCredentials([usernamePassword(
                    credentialsId: "${DOCKERHUB_CREDENTIALS_ID}",
                    usernameVariable: 'DOCKERHUB_USER',
                    passwordVariable: 'DOCKERHUB_TOKEN'
                )]) {
                    sh '''
                        set +x
                        echo "$DOCKERHUB_TOKEN" | docker login --username "$DOCKERHUB_USER" --password-stdin
                        docker tag ${IMAGE_NAME}:${IMAGE_TAG} ${DOCKERHUB_NAMESPACE}/${IMAGE_NAME}:${IMAGE_TAG}
                        docker push ${DOCKERHUB_NAMESPACE}/${IMAGE_NAME}:${IMAGE_TAG}
                        docker logout
                    '''
                }
            }
        }
    }

    post {
        always {
            script {
                echo "Résultat final du pipeline : ${currentBuild.currentResult}"
            }
            archiveArtifacts artifacts: 'reports/*', allowEmptyArchive: true, fingerprint: true
            sh 'bash scripts/cleanup.sh || true'
            // Retirer les images de test après archivage ; aucune publication implicite.
            sh '''
                docker logout >/dev/null 2>&1 || true
                docker image rm "${IMAGE_NAME}:${IMAGE_TAG}" >/dev/null 2>&1 || true
                if [ "$SECURITY_DEMO" = "trivy" ]; then
                    docker image rm python:3.8.0-slim-buster >/dev/null 2>&1 || true
                fi
            '''
        }
        success {
            echo 'Toutes les étapes bloquantes ont réussi.'
        }
        failure {
            echo 'Livraison bloquée : consulter le stage en échec et les rapports archivés.'
        }
        cleanup {
            deleteDir()
        }
    }
}
