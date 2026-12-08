package com.dinemaster.feedback.dto;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

public record FeedbackSubmissionRequest(
        @NotBlank @Size(max = 4096) String token,
        @Min(1) @Max(5) int rating,
        @Size(max = 1000) String comment) { }
