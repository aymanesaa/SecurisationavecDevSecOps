package com.devsecops.controller;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;

class HelloControllerTest {

    private final HelloController controller = new HelloController();

    @Test
    void helloReturnsWelcomeMessage() {
        assertEquals("Bienvenue dans l'API DevSecOps !", controller.hello().message());
    }

    @Test
    void healthReturnsUpStatus() {
        assertEquals("UP", controller.health().status());
    }
}
