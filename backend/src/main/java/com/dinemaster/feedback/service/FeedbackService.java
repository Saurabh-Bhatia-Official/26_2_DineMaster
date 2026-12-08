package com.dinemaster.feedback.service;

import com.dinemaster.auth.service.JwtService;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Map;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;
import org.springframework.web.util.UriComponentsBuilder;

@Service
public class FeedbackService {
    private final JdbcTemplate jdbc;
    private final JwtService jwt;
    private final String feedbackBaseUrl;

    public FeedbackService(JdbcTemplate jdbc, JwtService jwt,
            @Value("${dinemaster.guest.feedback-base-url:https://26-2-dine-master.vercel.app/guest-feedback}")
            String feedbackBaseUrl) {
        this.jdbc = jdbc;
        this.jwt = jwt;
        this.feedbackBaseUrl = feedbackBaseUrl;
    }

    public String urlForInvoice(long invoiceId, long branchId) {
        String token = jwt.createInvoiceFeedbackToken(invoiceId, branchId);
        return UriComponentsBuilder.fromUriString(feedbackBaseUrl)
                .replaceQueryParam("t", token).build().encode().toUriString();
    }

    @Transactional(readOnly = true)
    public Map<String, Object> context(String token) {
        JwtService.InvoiceFeedbackScope scope = parse(token);
        List<Map<String, Object>> rows = jdbc.queryForList("""
                SELECT i.invoice_no AS \"invoiceNumber\", r.name AS \"branchName\",
                       i.issued_at AS \"issuedAt\",
                       EXISTS(SELECT 1 FROM customer_feedback f WHERE f.invoice_id = i.id) AS submitted
                FROM invoices i JOIN restaurants r ON r.id = i.branch_id
                WHERE i.id = ? AND i.branch_id = ? AND r.is_active = TRUE
                """, scope.invoiceId(), scope.branchId());
        if (rows.isEmpty()) throw new ResponseStatusException(HttpStatus.GONE, "Feedback link is invalid or expired");
        Map<String, Object> result = rows.getFirst();
        result.put("expiresAt", scope.expiresAt());
        return result;
    }

    @Transactional
    public void submit(String token, int rating, String comment, java.util.UUID idempotencyKey) {
        JwtService.InvoiceFeedbackScope scope = parse(token);
        Integer invoiceExists = jdbc.queryForObject("""
                SELECT count(*) FROM invoices i JOIN restaurants r ON r.id = i.branch_id
                WHERE i.id = ? AND i.branch_id = ? AND r.is_active = TRUE
                """, Integer.class, scope.invoiceId(), scope.branchId());
        if (invoiceExists == null || invoiceExists == 0) {
            throw new ResponseStatusException(HttpStatus.GONE, "Feedback link is invalid or expired");
        }
        Integer existing = jdbc.queryForObject("SELECT count(*) FROM customer_feedback WHERE invoice_id = ?",
                Integer.class, scope.invoiceId());
        if (existing != null && existing > 0) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Feedback was already submitted for this bill");
        }
        try {
            int inserted = jdbc.update("""
                    INSERT INTO customer_feedback(tenant_id, branch_id, invoice_id, rating, comment, idempotency_key)
                    SELECT i.tenant_id, i.branch_id, i.id, ?, ?, ? FROM invoices i
                    WHERE i.id = ? AND i.branch_id = ?
                    ON CONFLICT (invoice_id) DO NOTHING
                    """, rating, blankToNull(comment), idempotencyKey, scope.invoiceId(), scope.branchId());
            if (inserted == 0) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "Feedback was already submitted for this bill");
            }
        } catch (org.springframework.dao.DuplicateKeyException ex) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "This feedback request was already submitted");
        }
    }

    @Transactional(readOnly = true)
    public List<Map<String, Object>> list(Long branchId, OffsetDateTime from, OffsetDateTime to) {
        if (from == null && to == null) {
            return jdbc.queryForList("""
                    SELECT f.id, f.rating, f.comment, f.submitted_at AS \"submittedAt\",
                           i.invoice_no AS \"invoiceNumber\"
                    FROM customer_feedback f JOIN invoices i ON i.id = f.invoice_id
                    WHERE f.branch_id = ? ORDER BY f.submitted_at DESC LIMIT 500
                    """, branchId);
        }
        if (from == null || to == null || !to.isAfter(from)
                || java.time.Duration.between(from, to).toDays() > 93) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                    "Provide both dates for a valid range no longer than 93 days");
        }
        return jdbc.queryForList("""
                SELECT f.id, f.rating, f.comment, f.submitted_at AS \"submittedAt\",
                       i.invoice_no AS \"invoiceNumber\"
                FROM customer_feedback f JOIN invoices i ON i.id = f.invoice_id
                WHERE f.branch_id = ? AND f.submitted_at >= ? AND f.submitted_at < ?
                ORDER BY f.submitted_at DESC LIMIT 500
                """, branchId, from, to);
    }

    private JwtService.InvoiceFeedbackScope parse(String token) {
        try {
            return jwt.invoiceFeedbackScope(token);
        } catch (io.jsonwebtoken.JwtException | IllegalArgumentException ex) {
            throw new ResponseStatusException(HttpStatus.GONE, "Feedback link is invalid or expired");
        }
    }

    private String blankToNull(String value) {
        return value == null || value.isBlank() ? null : value.trim();
    }
}
