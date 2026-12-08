package com.dinemaster.feedback.controller;

import com.dinemaster.feedback.dto.FeedbackSubmissionRequest;
import com.dinemaster.feedback.service.FeedbackService;
import com.dinemaster.qr.service.GuestRateLimiter;
import com.dinemaster.security.BranchScopeService;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class FeedbackController {
    private final FeedbackService feedback;
    private final GuestRateLimiter rateLimiter;
    private final BranchScopeService branchScope;

    public FeedbackController(FeedbackService feedback, GuestRateLimiter rateLimiter,
            BranchScopeService branchScope) {
        this.feedback = feedback;
        this.rateLimiter = rateLimiter;
        this.branchScope = branchScope;
    }

    @GetMapping("/guest/feedback")
    public ResponseEntity<?> context(@RequestParam("t") String token, HttpServletRequest request) {
        if (!allow(request)) return tooManyRequests();
        return ResponseEntity.ok(feedback.context(token));
    }

    @PostMapping("/guest/feedback")
    public ResponseEntity<?> submit(@Valid @RequestBody FeedbackSubmissionRequest body,
            @RequestHeader("Idempotency-Key") UUID idempotencyKey, HttpServletRequest request) {
        if (!allow(request)) return tooManyRequests();
        feedback.submit(body.token(), body.rating(), body.comment(), idempotencyKey);
        return ResponseEntity.status(HttpStatus.CREATED).body(Map.of("submitted", true));
    }

    @GetMapping("/api/v1/branches/{branchId}/feedback")
    @PreAuthorize("hasAuthority('feedback:view')")
    public List<Map<String, Object>> list(@PathVariable Long branchId,
            @RequestParam(required = false) OffsetDateTime from,
            @RequestParam(required = false) OffsetDateTime to,
            Authentication authentication) {
        branchScope.requireBranch(authentication, branchId);
        return feedback.list(branchId, from, to);
    }

    private boolean allow(HttpServletRequest request) {
        return rateLimiter.allow(request.getRemoteAddr() == null ? "unknown" : request.getRemoteAddr());
    }

    private ResponseEntity<Map<String, String>> tooManyRequests() {
        return ResponseEntity.status(HttpStatus.TOO_MANY_REQUESTS)
                .body(Map.of("error", "Feedback request limit exceeded. Please try again shortly."));
    }
}
