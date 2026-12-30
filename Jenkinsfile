pipeline {
    // With only Built-In Node available, `any` schedules the job there.
    agent any

    parameters {
        booleanParam(name: 'PUSH_IMAGE', defaultValue: false, description: 'Autoriser explicitement le push Docker Hub après réussite de tous les scans')
        string(name: 'DOCKERHUB_NAMESPACE', defaultValue: '', description: 'Namespace Docker Hub (laisser vide pour désactiver la publication)')
        choice(name: 'SECURITY_DEMO', choices: ['none', 'gitleaks', 'semgrep', 'trivy'], description: 'Scénario de démonstration isolé ; toute démo désactive la publication')
    }

    options {
        timestamps()
        timeout(time: 60, unit: 'MINUTES')
        disableConcurrentBuilds()
        buildDiscarder(logRotator(numToKeepStr: '20'))
    }

    tools {
        // Déclarer cette installation dans Manage Jenkins > Tools.
        jdk 'jdk-21'
    }

    environment {
        IMAGE_NAME = 'devsecops-app'
        IMAGE_TAG = "${BUILD_NUMBER}"
        DOCKERHUB_CREDENTIALS_ID = 'dockerhub-devsecops'
        // Nom affiché par `docker ps` pour le conteneur Jenkins de cette installation.
        JENKINS_CONTAINER_NAME = 'jenkins'
        GITLEAKS_IMAGE = 'zricethezav/gitleaks:v8.30.1'
        SEMGREP_IMAGE = 'semgrep/semgrep:1.190.0'
        TRIVY_IMAGE = 'aquasec/trivy:0.77.0'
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
                script {
                    // Inspecter le conteneur Jenkins nommé pour trouver le volume réellement monté sur JENKINS_HOME.
                    def volume = sh(
                        returnStdout: true,
                        script: '''
                            for mount in $(docker inspect "$JENKINS_CONTAINER_NAME" --format '{{range .Mounts}}{{.Name}}:{{.Destination}} {{end}}' 2>/dev/null); do
                                case "$mount" in
                                    *:/var/jenkins_home) echo "${mount%%:/var/jenkins_home}" ;;
                                esac
                            done
                        '''
                    ).trim()
                    if (volume) {
                        echo "Scanners conteneurisés ; volume Jenkins partagé : ${volume}"
                    } else {
                        echo 'Volume Jenkins Docker non détecté : les CLIs scanner du nœud seront utilisés.'
                    }
                }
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
                    volume="$(for mount in $(docker inspect "$JENKINS_CONTAINER_NAME" --format '{{range .Mounts}}{{.Name}}:{{.Destination}} {{end}}' 2>/dev/null); do
                        case "$mount" in
                            *:/var/jenkins_home) echo "${mount%%:/var/jenkins_home}" ;;
                        esac
                    done)"
                    if [ -z "$volume" ]; then
                        volume="$(docker volume ls --format '{{.Name}}' | grep -E '(^|_)jenkins_home$' | head -n 1 || true)"
                    fi
                    if [ -n "$volume" ]; then
                        docker run --rm --mount "type=volume,source=$volume,target=/var/jenkins_home" \
                            --workdir "$WORKSPACE" "$GITLEAKS_IMAGE" version
                        docker run --rm --mount "type=volume,source=$volume,target=/var/jenkins_home" \
                            --workdir "$WORKSPACE" "$GITLEAKS_IMAGE" dir . --config .gitleaks.toml \
                            --report-format json --report-path reports/gitleaks-dir.json --redact
                        docker run --rm --mount "type=volume,source=$volume,target=/var/jenkins_home" \
                            --workdir "$WORKSPACE" "$GITLEAKS_IMAGE" git . --config .gitleaks.toml \
                            --report-format json --report-path reports/gitleaks-git.json --redact
                    else
                        gitleaks version
                        gitleaks dir . --config .gitleaks.toml --report-format json \
                            --report-path reports/gitleaks-dir.json --redact
                        gitleaks git . --config .gitleaks.toml --report-format json \
                            --report-path reports/gitleaks-git.json --redact
                    fi
                '''
            }
        }

        stage('Semgrep SAST') {
            steps {
                sh '''
                    mkdir -p reports
                    volume="$(for mount in $(docker inspect "$JENKINS_CONTAINER_NAME" --format '{{range .Mounts}}{{.Name}}:{{.Destination}} {{end}}' 2>/dev/null); do
                        case "$mount" in
                            *:/var/jenkins_home) echo "${mount%%:/var/jenkins_home}" ;;
                        esac
                    done)"
                    if [ -z "$volume" ]; then
                        volume="$(docker volume ls --format '{{.Name}}' | grep -E '(^|_)jenkins_home$' | head -n 1 || true)"
                    fi
                    if [ -n "$volume" ]; then
                        docker run --rm --mount "type=volume,source=$volume,target=/var/jenkins_home" \
                            --workdir "$WORKSPACE" "$SEMGREP_IMAGE" semgrep --version
                        docker run --rm --mount "type=volume,source=$volume,target=/var/jenkins_home" \
                            --workdir "$WORKSPACE" "$SEMGREP_IMAGE" semgrep scan --config p/java \
                            --config .semgrep/rules.yaml --no-git-ignore --severity ERROR --error \
                            --json --output reports/semgrep.json src/main/java
                    else
                        semgrep --version
                        semgrep scan --config p/java --config .semgrep/rules.yaml --no-git-ignore \
                            --severity ERROR --error --json --output reports/semgrep.json src/main/java
                    fi
                '''
            }
        }

        stage('Docker build') {
            steps {
                sh 'docker build --pull -t ${IMAGE_NAME}:${IMAGE_TAG} .'
            }
        }

        stage('Trivy image scan') {
            steps {
                sh '''
                    mkdir -p reports
                    scan_image="${IMAGE_NAME}:${IMAGE_TAG}"
                    if [ "$SECURITY_DEMO" = "trivy" ]; then
                        scan_image='python:3.8.0-slim-buster'
                        docker pull "$scan_image"
                        echo "Démonstration Trivy : scan isolé de $scan_image (publication désactivée)."
                    fi
                    volume="$(for mount in $(docker inspect "$JENKINS_CONTAINER_NAME" --format '{{range .Mounts}}{{.Name}}:{{.Destination}} {{end}}' 2>/dev/null); do
                        case "$mount" in
                            *:/var/jenkins_home) echo "${mount%%:/var/jenkins_home}" ;;
                        esac
                    done)"
                    if [ -z "$volume" ]; then
                        volume="$(docker volume ls --format '{{.Name}}' | grep -E '(^|_)jenkins_home$' | head -n 1 || true)"
                    fi
                    set +e
                    if [ -n "$volume" ]; then
                        docker run --rm "$TRIVY_IMAGE" version
                        docker save --output reports/.trivy-image-to-scan.tar "$scan_image"
                        docker run --rm --mount "type=volume,source=$volume,target=/var/jenkins_home" \
                            --mount type=volume,source=devsecops-trivy-cache,target=/root/.cache/trivy \
                            --workdir "$WORKSPACE" "$TRIVY_IMAGE" image --input reports/.trivy-image-to-scan.tar \
                            --scanners vuln --severity HIGH,CRITICAL --format json --output reports/trivy-image.json --exit-code 1
                        scan_status=$?
                        docker run --rm --mount "type=volume,source=$volume,target=/var/jenkins_home" \
                            --workdir "$WORKSPACE" "$TRIVY_IMAGE" convert --scanners vuln --format table \
                            --output reports/trivy-image.txt reports/trivy-image.json
                        table_status=$?
                    else
                        trivy --version
                        trivy image --scanners vuln --severity HIGH,CRITICAL --format json \
                            --output reports/trivy-image.json --exit-code 1 "$scan_image"
                        scan_status=$?
                        trivy convert --scanners vuln --format table --output reports/trivy-image.txt reports/trivy-image.json
                        table_status=$?
                    fi
                    set -e
                    rm -f reports/.trivy-image-to-scan.tar
                    [ -f reports/trivy-image.txt ] && cat reports/trivy-image.txt
                    if [ "$scan_status" -ne 0 ]; then exit "$scan_status"; fi
                    exit "$table_status"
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
            sh '''
                rm -f reports/.trivy-image-to-scan.tar || true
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
