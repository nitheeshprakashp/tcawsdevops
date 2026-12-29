
pipeline {
    agent any

    options {
        timestamps()
        disableConcurrentBuilds()
        timeout(time: 30, unit: 'MINUTES')
    }

    environment {
        AWS_CLI       = '/usr/local/bin/aws'
        AWS_REGION    = 'ap-south-1'
        ECR_URI       = '132264293773.dkr.ecr.ap-south-1.amazonaws.com/django-v2'
        INSTANCE_ID   = 'i-0276c17029740b66b'
        HEALTH_URL    = 'https://djangov2.tc-2026-0009.nixlabs.in/health'
        IMAGE_TAG     = ''
        COMMIT_SHA    = ''
        IMAGE_NAME    = ''
    }

    stages {

        stage('Checkout') {
            steps {
                checkout scm

                script {
                    env.COMMIT_SHA = sh(
                        script: 'git rev-parse HEAD',
                        returnStdout: true
                    ).trim()

                    env.IMAGE_TAG = env.COMMIT_SHA
                    env.IMAGE_NAME = "${env.ECR_URI}:${env.COMMIT_SHA}"

                    echo "Building commit: ${env.COMMIT_SHA}"
                }
            }
        }

        stage('Test') {
            steps {
                sh '''
                    docker run --rm \
                      -v "$WORKSPACE:/app" \
                      -w /app \
                      -e DB_ENGINE=sqlite \
                      -e APP_VERSION="$COMMIT_SHA" \
                      python:3.12-slim \
                      bash -c "pip install -r requirements.txt && echo 'INTENTIONAL FAILURE TEST' && exit 1"
                '''
            }
        }

        stage('Build') {
            steps {
                sh '''
                    docker build \
                      --build-arg APP_VERSION="$COMMIT_SHA" \
                      -t "$IMAGE_NAME" .
                '''
            }
        }

        stage('Scan') {
            steps {
                sh '''
                    trivy image \
                      --severity CRITICAL \
                      --exit-code 0 \
                      --format table \
                      --output trivy-report.txt \
                      "$IMAGE_NAME"

                    trivy image \
                      --severity CRITICAL \
                      --exit-code 1 \
                      "$IMAGE_NAME"
                '''
            }
        }

        stage('Push') {
            steps {
                sh '''
                    $AWS_CLI ecr get-login-password \
                      --region "$AWS_REGION" |
                    docker login \
                      --username AWS \
                      --password-stdin "$ECR_URI"

                    docker push "$IMAGE_NAME"
                '''
            }
        }

        stage('Deploy') {
            steps {
                script {
                    def commandId = sh(
                        script: """
                            $AWS_CLI ssm send-command \
                              --region ${AWS_REGION} \
                              --instance-ids ${INSTANCE_ID} \
                              --document-name AWS-RunShellScript \
                              --parameters 'commands=["sudo /opt/django-v3-deploy/deploy.sh ${COMMIT_SHA}"]' \
                              --query 'Command.CommandId' \
                              --output text
                        """,
                        returnStdout: true
                    ).trim()

                    echo "SSM Command ID: ${commandId}"

                    def status = 'Pending'

                    for (int i = 0; i < 120; i++) {
                        sleep(time: 5, unit: 'SECONDS')

                        status = sh(
                            script: """
                                $AWS_CLI ssm get-command-invocation \
                                  --region ${AWS_REGION} \
                                  --command-id ${commandId} \
                                  --instance-id ${INSTANCE_ID} \
                                  --query Status \
                                  --output text 2>/dev/null || echo Pending
                            """,
                            returnStdout: true
                        ).trim()

                        echo "Deployment status: ${status}"

                        if (status == 'Success') {
                            break
                        }

                        if (['Failed', 'TimedOut', 'Cancelled'].contains(status)) {
                            error("SSM deployment failed: ${status}")
                        }
                    }

                    if (status != 'Success') {
                        error("SSM deployment timed out: ${status}")
                    }

                    sh """
                        $AWS_CLI ssm get-command-invocation \
                          --region ${AWS_REGION} \
                          --command-id ${commandId} \
                          --instance-id ${INSTANCE_ID} \
                          --query StandardOutputContent \
                          --output text
                    """
                }
            }
        }

        stage('Verify') {
            steps {
                sh '''
                    for i in $(seq 1 12); do
                        RESPONSE=$(curl -ksS --max-time 10 "$HEALTH_URL" || true)

                        echo "Health response: $RESPONSE"

                        if echo "$RESPONSE" | python3 -c '
import json, sys
data = json.load(sys.stdin)
sys.exit(0 if data.get("status") == "ok"
         and data.get("version") == sys.argv[1] else 1)
' "$COMMIT_SHA"; then
                            echo "Deployment verified successfully."
                            exit 0
                        fi

                        sleep 10
                    done

                    echo "Deployment verification failed."
                    exit 1
                '''
            }
        }
    }

    post {
        always {
            archiveArtifacts(
                artifacts: 'trivy-report.txt',
                allowEmptyArchive: true
            )
        }

        success {
            echo "Pipeline completed successfully."
        }

        failure {
            echo "Pipeline failed. Check the failed stage and console output."
        }
    }
}
