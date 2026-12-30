package com.devsecops.controller;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class HelloController {

    @GetMapping("/api/hello")
    public ApiMessage hello() {
        return new ApiMessage("Bienvenue dans l'API DevSecOps !");
    }

    @GetMapping("/api/health")
    public ApiStatus health() {
        return new ApiStatus("UP");
    }

    public record ApiMessage(String message) { }

    public record ApiStatus(String status) { }
}
