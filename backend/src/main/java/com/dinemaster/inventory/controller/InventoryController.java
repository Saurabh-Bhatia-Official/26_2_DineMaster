package com.dinemaster.inventory.controller;



import com.dinemaster.inventory.dto.InventoryRequest;
import com.dinemaster.inventory.dto.StockAdjustmentRequest;
import com.dinemaster.inventory.entity.InventoryItem;
import com.dinemaster.inventory.repository.InventoryRepository;
import com.dinemaster.orders.entity.Order;
import com.dinemaster.restaurant.entity.Restaurant;
import com.dinemaster.restaurant.repository.RestaurantRepository;

import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.Authentication;
import com.dinemaster.security.BranchScopeService;
import com.dinemaster.inventory.service.InventoryStockService;
import com.dinemaster.notification.NotificationRepository;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.web.bind.annotation.*;
import java.math.BigDecimal;
import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/v1/inventory")
public class InventoryController {
    private final InventoryRepository inventoryRepository;
    private final RestaurantRepository restaurantRepository;
    private final BranchScopeService branchScope;
    private final InventoryStockService stock;
    private final JdbcTemplate jdbc;
    private final NotificationRepository notifications;

    public InventoryController(InventoryRepository inventoryRepository, RestaurantRepository restaurantRepository,
            BranchScopeService branchScope, InventoryStockService stock, JdbcTemplate jdbc,
            NotificationRepository notifications) {
        this.inventoryRepository = inventoryRepository;
        this.restaurantRepository = restaurantRepository;
        this.branchScope = branchScope;
        this.stock = stock;
        this.jdbc = jdbc;
        this.notifications = notifications;
    }

    @GetMapping
    @PreAuthorize("hasAuthority('inventory:view')")
    public List<InventoryItem> list(@RequestParam Long restaurantId, Authentication authentication) {
        branchScope.requireBranch(authentication, restaurantId);
        return inventoryRepository.findByRestaurant_IdOrderByItemNameAsc(restaurantId);
    }

    @PostMapping
    @PreAuthorize("hasAuthority('inventory:receive')")
    @Transactional
    public ResponseEntity<?> create(
            @Valid @RequestBody InventoryRequest request, Authentication authentication) {
        branchScope.requireBranch(authentication, request.restaurantId());
        Restaurant restaurant = restaurantRepository.findById(request.restaurantId()).orElse(null);
        if (restaurant == null)
            return ResponseEntity.badRequest().body(Map.of("error", "Restaurant not found"));
        InventoryItem item = new InventoryItem();
        copy(request, item, restaurant);
        item = inventoryRepository.save(item);
        if (item.getCurrentStock().signum() > 0)
            stock.receive(item, item.getCurrentStock(), item.getExpiryDate(), item.getUnitCost(), "PURCHASE", "INITIAL", item.getId());
        return ResponseEntity.status(HttpStatus.CREATED).body(item);
    }

    @PutMapping("/{id}")
    @PreAuthorize("hasAuthority('inventory:receive')")
    @Transactional
    public ResponseEntity<?> update(@PathVariable Long id, @Valid @RequestBody InventoryRequest request,
            Authentication authentication) {
        branchScope.requireBranch(authentication, request.restaurantId());
        InventoryItem item = inventoryRepository.findById(id).orElse(null);
        if (item == null)
            return ResponseEntity.notFound().build();
        branchScope.requireBranch(authentication, item.getRestaurantId());
        Restaurant restaurant = restaurantRepository.findById(request.restaurantId()).orElse(null);
        if (restaurant == null)
            return ResponseEntity.badRequest().body(Map.of("error", "Restaurant not found"));
        BigDecimal before = item.getCurrentStock();
        copy(request, item, restaurant);
        BigDecimal after = request.currentStock();
        stock.reconcile(item, before, after, "ADJUSTMENT", "INVENTORY_UPDATE", item.getId());
        InventoryItem saved = inventoryRepository.save(item);
        notifyIfStockBecameLow(saved, before, after);
        return ResponseEntity.ok(saved);
    }

    @PatchMapping("/{id}/stock")
    @PreAuthorize("hasAuthority('inventory:adjust')")
    @Transactional
    public ResponseEntity<?> adjustStock(@PathVariable Long id, @Valid @RequestBody StockAdjustmentRequest request,
            Authentication authentication) {
        InventoryItem item = inventoryRepository.findById(id).orElse(null);
        if (item == null)
            return ResponseEntity.notFound().build();
        branchScope.requireBranch(authentication, item.getRestaurantId());
        BigDecimal current = item.getCurrentStock();
        BigDecimal quantity = request.quantity();
        BigDecimal updated = switch (request.mode().trim().toLowerCase()) {
            case "add" -> current.add(quantity);
            case "deduct" -> current.subtract(quantity);
            case "set" -> quantity;
            default -> null;
        };
        if (updated == null || updated.signum() < 0) {
            return ResponseEntity.badRequest().body(Map.of("error", "Invalid stock adjustment"));
        }
        stock.reconcile(item, current, updated,
                "add".equalsIgnoreCase(request.mode().trim()) ? "PURCHASE" : "ADJUSTMENT", "MANUAL", item.getId());
        item.setCurrentStock(updated);
        InventoryItem saved = inventoryRepository.save(item);
        notifyIfStockBecameLow(saved, current, updated);
        return ResponseEntity.ok(saved);
    }

    @DeleteMapping("/{id}")
    @PreAuthorize("hasAnyRole('OWNER','MANAGER')")
    public ResponseEntity<?> delete(@PathVariable Long id, Authentication authentication) {
        InventoryItem item = inventoryRepository.findById(id).orElse(null);
        if (item == null)
            return ResponseEntity.notFound().build();
        branchScope.requireBranch(authentication, item.getRestaurantId());
        Integer references = jdbc.queryForObject("""
                SELECT (SELECT COUNT(*) FROM recipe_items WHERE ingredient_id = ?) +
                       (SELECT COUNT(*) FROM stock_batches WHERE inventory_id = ?) +
                       (SELECT COUNT(*) FROM stock_movements WHERE inventory_id = ?)
                """, Integer.class, id, id, id);
        if (references != null && references > 0)
            return ResponseEntity.status(HttpStatus.CONFLICT)
                    .body(Map.of("error", "Ingredient has recipe or stock history and cannot be deleted"));
        inventoryRepository.delete(item);
        return ResponseEntity.noContent().build();
    }

    private void copy(InventoryRequest request, InventoryItem item, Restaurant restaurant) {
        item.setItemName(request.itemName().trim());
        item.setCurrentStock(request.currentStock());
        item.setUnit(request.unit().trim());
        item.setLowStockThreshold(request.lowStockThreshold());
        item.setExpiryDate(request.expiryDate());
        if (request.unitCost() != null) item.setUnitCost(request.unitCost());
        item.setRestaurant(restaurant);
    }

    private void notifyIfStockBecameLow(InventoryItem item, BigDecimal before, BigDecimal after) {
        BigDecimal threshold = item.getLowStockThreshold();
        if (before.compareTo(threshold) > 0 && after.compareTo(threshold) <= 0) {
            Restaurant branch = item.getRestaurant();
            notifications.createForRoles(branch.getTenantId(), branch.getId(),
                    List.of("INVENTORY_MANAGER", "MANAGER", "OWNER"), "LOW_STOCK", "Low stock alert",
                    item.getItemName() + " is low: " + after.stripTrailingZeros().toPlainString()
                            + " " + item.getUnit() + " remaining.",
                    "INVENTORY", item.getId());
        }
    }
}
