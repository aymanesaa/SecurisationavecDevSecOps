package com.devsecops;

import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.web.server.context.WebServerApplicationContext;
import org.springframework.context.ConfigurableApplicationContext;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

class HelloApiIntegrationTest {

    private static ConfigurableApplicationContext context;
    private static HttpClient client;
    private static String baseUrl;

    @BeforeAll
    static void startApplication() {
        context = SpringApplication.run(DevSecOpsApplication.class, "--server.port=0");
        int port = ((WebServerApplicationContext) context).getWebServer().getPort();
        baseUrl = "http://127.0.0.1:" + port;
        client = HttpClient.newHttpClient();
    }

    @AfterAll
    static void stopApplication() {
        if (context != null) {
            context.close();
        }
    }

    @Test
    void helloEndpointReturnsWelcomeJson() throws Exception {
        HttpResponse<String> response = get("/api/hello");
        assertEquals(200, response.statusCode());
        assertTrue(response.body().contains("\"message\":\"Bienvenue dans l'API DevSecOps !\""));
    }

    @Test
    void healthEndpointReturnsUpJson() throws Exception {
        HttpResponse<String> response = get("/api/health");
        assertEquals(200, response.statusCode());
        assertTrue(response.body().contains("\"status\":\"UP\""));
    }

    private static HttpResponse<String> get(String path) throws Exception {
        HttpRequest request = HttpRequest.newBuilder(URI.create(baseUrl + path)).GET().build();
        return client.send(request, HttpResponse.BodyHandlers.ofString());
    }
}
