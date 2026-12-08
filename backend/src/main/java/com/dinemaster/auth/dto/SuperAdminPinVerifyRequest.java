package com.dinemaster.auth.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;

public record SuperAdminPinVerifyRequest(
        @NotBlank String username,
        @NotBlank @Pattern(regexp = "[0-9]{6}", message = "PIN must contain exactly six digits") String pin) { }
