package com.dinemaster.attendance.dto;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import java.time.OffsetDateTime;

public record ShiftRequest(
        @NotNull Long staffId,
        @NotNull OffsetDateTime startsAt,
        @NotNull OffsetDateTime endsAt,
        @Min(0) @Max(720) Integer breakMinutes,
        @Size(max = 500) String notes) { }
