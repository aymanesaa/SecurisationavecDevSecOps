# Build sous JDK 21 avec le Maven Wrapper du projet.
FROM maven:3.9.16-eclipse-temurin-21 AS build
WORKDIR /workspace
COPY .mvn/ .mvn/
COPY mvnw pom.xml ./
COPY src/ src/
RUN chmod +x mvnw && ./mvnw -B -ntp clean package -DskipTests

# Runtime JRE 21 léger, sans Maven ni sources.
FROM eclipse-temurin:21-jre-alpine
# Appliquer les correctifs de sécurité Alpine disponibles au moment du build.
RUN apk upgrade --no-cache
WORKDIR /app
RUN addgroup -S -g 10001 app && adduser -S -D -H -u 10001 -G app app
COPY --from=build --chown=10001:10001 /workspace/target/devsecops-app.jar /app/app.jar
USER 10001:10001
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s --start-period=20s --retries=3 \
  CMD wget -q -O /dev/null http://127.0.0.1:8080/api/health || exit 1
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75.0", "-jar", "/app/app.jar"]
