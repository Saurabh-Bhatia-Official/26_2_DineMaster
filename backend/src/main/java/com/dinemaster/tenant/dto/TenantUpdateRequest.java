package com.dinemaster.tenant.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

public record TenantUpdateRequest(@NotBlank @Size(max = 150) String name) { }
