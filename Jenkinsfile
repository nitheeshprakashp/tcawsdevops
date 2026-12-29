pipeline {
    agent any

    options {
        timestamps()
        disableConcurrentBuilds()
    }

    environment {
        AWS_CLI       = '/usr/local/bin/aws'
        AWS_REGION    = 'ap-south-1'
        ECR_URI       = '132264293773.dkr.ecr.ap-south-1.amazonaws.com/django-v2'
        INSTANCE_ID   = 'i-0276c17029740b66b'
        HEALTH_URL    = 'https://djangov2.tc-2026-0009.nixlabs.in/health'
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
                    env.IMAGE_URI = "${env.ECR_URI}:${env.COMMIT_SHA}"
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
                      bash -c "pip install -r requirements.txt && python manage.py test"
                '''
            }
        }

        stage('Build') {
            steps {
                sh '''
                    docker build \
                      --build-arg APP_VERSION="$COMMIT_SHA" \
                      -t "$IMAGE_URI" .
                '''
            }
        }

        stage('Scan') {
            steps {
                sh '''
                    trivy image \
                      --severity CRITICAL \
                      --exit-code 1 \
                      --format table \
                      --output trivy-report.txt \
                      "$IMAGE_URI"
                '''
            }
        }

        stage('Push') {
            steps {
                sh '''
                    set -e
                    $AWS_CLI ecr get-login-password --region "$AWS_REGION" |
                      docker login --username AWS --password-stdin \
                      132264293773.dkr.ecr.ap-south-1.amazonaws.com

                    docker push "$IMAGE_URI"
                '''
            }
        }

        stage('Deploy') {
            steps {
                sh '''
                    set -e

                    COMMAND_ID=$($AWS_CLI ssm send-command \
                      --instance-ids "$INSTANCE_ID" \
                      --document-name AWS-RunShellScript \
                      --parameters "commands=[\\"/bin/bash /opt/django-v3-deploy/deploy.sh $COMMIT_SHA\\"]" \
                      --region "$AWS_REGION" \
                      --query 'Command.CommandId' \
                      --output text)

                    echo "SSM Command: $COMMAND_ID"

                    for i in $(seq 1 120); do
                      STATUS=$($AWS_CLI ssm get-command-invocation \
                        --command-id "$COMMAND_ID" \
                        --instance-id "$INSTANCE_ID" \
                        --region "$AWS_REGION" \
                        --query Status --output text 2>/dev/null || echo Pending)

                      echo "Deployment status: $STATUS"

                      case "$STATUS" in
                        Success)
                          $AWS_CLI ssm get-command-invocation \
                            --command-id "$COMMAND_ID" \
                            --instance-id "$INSTANCE_ID" \
                            --region "$AWS_REGION" \
                            --output json
                          exit 0
                          ;;
                        Failed|TimedOut|Cancelled)
                          $AWS_CLI ssm get-command-invocation \
                            --command-id "$COMMAND_ID" \
                            --instance-id "$INSTANCE_ID" \
                            --region "$AWS_REGION" \
                            --output json || true
                          exit 1
                          ;;
                      esac

                      sleep 5
                    done

                    echo "SSM deployment timed out."
                    exit 1
                '''
            }
        }

        stage('Verify') {
            steps {
                sh '''
                    set -e

                    for i in $(seq 1 18); do
                      RESPONSE=$(curl -fsS --max-time 10 "$HEALTH_URL" || true)

                      if [ -n "$RESPONSE" ] && \
                         echo "$RESPONSE" | python3 -c '
import json,sys
d=json.load(sys.stdin)
assert d.get("status") == "ok"
assert d.get("version") == "'"$COMMIT_SHA"'"
'
                      then
                        echo "Verified deployed SHA: $COMMIT_SHA"
                        echo "$RESPONSE"
                        exit 0
                      fi

                      echo "Health verification attempt $i/18 failed."
                      sleep 5
                    done

                    echo "ERROR: Application health verification failed."
                    exit 1
                '''
            }
        }
    }

    post {
        always {
            archiveArtifacts artifacts: 'trivy-report.txt',
                             allowEmptyArchive: true
        }
    }
}
