package com.dinemaster.auth.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

public record EdgeHostRevokeRequest(@NotBlank @Size(max = 500) String reason) { }
