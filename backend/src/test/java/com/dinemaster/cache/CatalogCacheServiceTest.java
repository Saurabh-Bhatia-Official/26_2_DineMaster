package com.dinemaster.cache;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.dinemaster.catalog.dto.MenuCacheResponse;
import com.dinemaster.catalog.entity.BranchProduct;
import com.dinemaster.catalog.entity.Category;
import com.dinemaster.catalog.entity.Product;
import com.dinemaster.catalog.repository.BranchProductRepository;
import com.dinemaster.catalog.repository.CategoryRepository;
import com.dinemaster.catalog.repository.ProductRepository;
import com.dinemaster.restaurant.repository.BranchHoursRepository;
import com.dinemaster.restaurant.repository.RestaurantRepository;
import java.math.BigDecimal;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

@ExtendWith(MockitoExtension.class)
class CatalogCacheServiceTest {
    @Mock
    private CategoryRepository categories;
    @Mock
    private ProductRepository products;
    @Mock
    private BranchProductRepository branchProducts;
    @Mock
    private RestaurantRepository branches;
    @Mock
    private BranchHoursRepository branchHours;
    @InjectMocks
    private CatalogCacheService catalogCacheService;

    @Test
    void branchMenuLoadsProductsOnceAndKeepsCategoryOrderAndBranchOverrides() {
        Category firstCategory = category(10L, "Lunch", true);
        Category inactiveCategory = category(20L, "Archived", false);
        Category secondCategory = category(30L, "Dessert", true);
        Product firstProduct = product(100L, firstCategory, "Soup", "12.00");
        Product secondProduct = product(200L, secondCategory, "Cake", "20.00");
        BranchProduct branchOverride = new BranchProduct();
        branchOverride.setProductId(100L);
        branchOverride.setAvailable(true);
        branchOverride.setPriceOverride(new BigDecimal("10.00"));

        when(categories.findAllByTenantIdAndDeletedAtIsNullOrderBySortOrderAscIdAsc(1L))
                .thenReturn(List.of(firstCategory, inactiveCategory, secondCategory));
        when(branchProducts.findByBranchId(2L)).thenReturn(List.of(branchOverride));
        when(products.findByRestaurant_IdAndCategoryRef_IdInAndAvailableTrue(2L, List.of(10L, 30L)))
                .thenReturn(List.of(firstProduct, secondProduct));

        MenuCacheResponse response = catalogCacheService.branchMenu(1L, 2L);

        assertThat(response.categories()).containsExactly(
                new MenuCacheResponse.Category(10L, "Lunch", 0,
                        List.of(new MenuCacheResponse.MenuItem(100L, "Soup", null,
                                new BigDecimal("10.00"), new BigDecimal("5.00"), null))),
                new MenuCacheResponse.Category(30L, "Dessert", 0,
                        List.of(new MenuCacheResponse.MenuItem(200L, "Cake", null,
                                new BigDecimal("20.00"), new BigDecimal("5.00"), null))));
        verify(products).findByRestaurant_IdAndCategoryRef_IdInAndAvailableTrue(2L, List.of(10L, 30L));
    }

    private static Category category(Long id, String name, boolean active) {
        Category category = new Category();
        category.setId(id);
        category.setName(name);
        category.setSortOrder(0);
        category.setActive(active);
        return category;
    }

    private static Product product(Long id, Category category, String name, String price) {
        Product product = new Product();
        product.setId(id);
        product.setCategoryRef(category);
        product.setName(name);
        product.setPrice(new BigDecimal(price));
        product.setGstPercentage(new BigDecimal("5.00"));
        return product;
    }
}
