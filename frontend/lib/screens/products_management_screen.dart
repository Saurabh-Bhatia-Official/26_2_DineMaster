import '../widgets/app_feedback.dart';
import 'dart:convert';
import 'package:dine_master/core/theme/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:file_picker/file_picker.dart' as fp;
import 'package:shared_preferences/shared_preferences.dart';
import '../core/api/api_mode.dart';
import '../core/database/database_helper.dart';
import '../services/backend_api_client.dart';
import '../repositories/settings_repository.dart';
import '../models/product_model.dart';
import '../widgets/food_attributes_badge.dart';
import '../services/dashboard_activity.dart';
import '../widgets/app_loaders.dart';
import '../widgets/responsive_dialog.dart';
import 'recipe_management_screen.dart';

class ProductsManagementScreen extends StatefulWidget {
  const ProductsManagementScreen({super.key});

  @override
  State<ProductsManagementScreen> createState() => _ProductsManagementScreenState();
}

class _ProductsManagementScreenState extends State<ProductsManagementScreen> {
  List<ProductModel> _products = [];
  bool _isLoading = true;
  List<String> _categories = ['All'];
  List<Map<String, dynamic>> _categoryRecords = [];
  String _selectedCategory = 'All';
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    DashboardActivity.register('/dashboard/products_manage', () {
      _loadCategories();
      _loadProducts();
    });
    _loadCategories();
    _loadProducts();
  }

  @override
  void dispose() {
    DashboardActivity.unregister('/dashboard/products_manage');
    super.dispose();
  }

  Future<void> _loadCategories() async {
    try {
      List<Map<String, dynamic>> cats;

      if (await ApiMode.useBackendApi()) {
        final response =
            await const BackendApiClient().getJson('/api/v1/categories');
        if (response is! List) {
          throw const FormatException('Unexpected categories response');
        }
        cats = response
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
      } else {
        final db = await DatabaseHelper.instance.database;
        cats = await db.query('categories');
      }

      if (!mounted) return;
      setState(() {
        _categoryRecords = cats;
        final dbCats = cats.map((c) => c['name'].toString()).toList();
        _categories = dbCats.isEmpty
            ? ['All', 'Starters', 'Main Course', 'Breads', 'Beverages', 'Desserts']
            : ['All', ...dbCats];
      });
    } catch (e) {
      debugPrint('Could not load categories: $e');
    }
  }
  Future<void> _loadProducts() async {
    try {
      List<Map<String, dynamic>> productMaps;

      if (kIsWeb) {
        final selectedRestaurant = DatabaseHelper.currentRestaurantId ?? 1;
        final response = await const BackendApiClient().getJson(
          '/api/v1/products/all?restaurantId=$selectedRestaurant',
        );

        if (response is! List) {
          throw const FormatException('Unexpected products response');
        }

        productMaps = response
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .where((item) {
              final restaurantId = item['restaurantId'] ??
                  (item['restaurant'] is Map
                      ? item['restaurant']['id']
                      : null);
              return restaurantId == null ||
                  restaurantId.toString() == selectedRestaurant.toString();
            })
            .where((item) =>
                _selectedCategory == 'All' ||
                item['category']?.toString() == _selectedCategory)
            .toList()
          ..sort((a, b) => (a['name'] ?? '')
              .toString()
              .compareTo((b['name'] ?? '').toString()));
      } else {
        final db = await DatabaseHelper.instance.database;
        final restId = DatabaseHelper.currentRestaurantId ?? 1;
        final whereClause = _selectedCategory == 'All'
            ? '(restaurant_id = ? OR restaurant_id IS NULL)'
            : '(restaurant_id = ? OR restaurant_id IS NULL) AND category = ?';
        final whereArgs = _selectedCategory == 'All'
            ? [restId]
            : [restId, _selectedCategory];

        productMaps = await db.query(
          'products',
          where: whereClause,
          whereArgs: whereArgs,
          orderBy: 'name ASC',
        );
      }

      if (!mounted) return;
      setState(() {
        _products = productMaps.map((m) => ProductModel.fromMap(m)).toList();
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Could not load products: $e');
      if (!mounted) return;
      setState(() => _isLoading = false);
      AppFeedback.showSnackBar(context, 
        SnackBar(content: Text('Could not load products: $e')),
      );
    }
  }
  List<ProductModel> get _filteredProducts {
    if (_searchQuery.trim().isEmpty) return _products;
    final q = _searchQuery.toLowerCase();
    return _products.where((p) {
      final nameMatches = p.name.toLowerCase().contains(q);
      final catMatches = p.category.toLowerCase().contains(q);
      final attrMatches = p.attributes.any((a) => a.toLowerCase().contains(q));
      final dietMatches = p.dietaryPreferences.any((d) => d.toLowerCase().contains(q));
      final tasteMatches = p.tastePreferences.any((t) => t.toLowerCase().contains(q));
      return nameMatches || catMatches || attrMatches || dietMatches || tasteMatches;
    }).toList();
  }

  Future<void> _showProductDialog([ProductModel? existingProduct]) async {
    final isEditing = existingProduct != null;
    final db = kIsWeb ? null : await DatabaseHelper.instance.database;

    // Load raw ingredients for recipe management.
    // Web uses backend integration; local SQLite remains for desktop/mobile.
    List<Map<String, dynamic>> ingredients = kIsWeb
        ? <Map<String, dynamic>>[]
        : await db!.query('inventory', orderBy: 'item_name ASC');
    // Load local recipe items only on desktop/mobile.
    List<Map<String, dynamic>> localRecipe = [];
    if (!kIsWeb && isEditing && existingProduct.id != null) {
      final recipeItems = await db!.rawQuery('''
        SELECT recipes.*, inventory.item_name as ingredient_name, inventory.unit
        FROM recipes
        JOIN inventory ON recipes.ingredient_id = inventory.id
        WHERE recipes.product_id = ?
      ''', [existingProduct.id]);
      localRecipe = recipeItems.map((item) => {
        'ingredient_id': item['ingredient_id'],
        'ingredient_name': item['ingredient_name'],
        'quantity_used': item['quantity_used'],
        'unit': item['unit'],
      }).toList();
    }
    final nameController = TextEditingController(text: existingProduct?.name ?? '');
    final priceController = TextEditingController(text: existingProduct != null ? existingProduct.price.toString() : '');
    final descController = TextEditingController(text: existingProduct?.description ?? '');
    final prepTimeController = TextEditingController(text: (existingProduct?.prepTime ?? 5).toString());
    final cookTimeController = TextEditingController(text: (existingProduct?.cookTime ?? 10).toString());
    final customNotesController = TextEditingController(text: existingProduct?.customDietaryNotes ?? '');
    final recipeQtyController = TextEditingController();
    final stepController = TextEditingController();
    int? selectedIngredientId;

    final localSteps = existingProduct?.recipeSteps != null && existingProduct!.recipeSteps!.isNotEmpty
        ? existingProduct.recipeSteps!.split('\n').where((s) => s.trim().isNotEmpty).toList()
        : <String>[];

    final ingredientsList = existingProduct?.ingredients != null && existingProduct!.ingredients!.isNotEmpty
        ? existingProduct.ingredients!.split(',').map((e) => e.trim()).where((s) => s.isNotEmpty).toList()
        : <String>[];

    String category = existingProduct?.category ?? (_categories.length > 1 ? _categories[1] : 'Starters');
    int productType = existingProduct?.isVeg ?? 1; // 1=Veg, 0=Non-Veg, 2=Egg, 3=Jain
    bool isAvailable = existingProduct?.isAvailable ?? true;
    double gstPercentage = existingProduct?.gstPercentage ?? 5.0;
    fp.PlatformFile? selectedImage;

    // Preferences & Attributes Sets
    final Set<String> dietaryPreferences = Set.from(existingProduct?.dietaryPreferences ?? []);
    final Set<String> tastePreferences = Set.from(existingProduct?.tastePreferences ?? []);
    final Set<String> attributes = Set.from(existingProduct?.attributes ?? []);

    final prefs = await SharedPreferences.getInstance();
    dynamic rawScale = prefs.getString('gst_scale') ?? '0.0,5.0,12.0,18.0,28.0';
    if (await ApiMode.useBackendApi()) {
      try {
        final remote = await SettingsRepository().getSettings(
          branchId: DatabaseHelper.currentRestaurantId,
        );
        rawScale = remote['gst_scale'] ?? rawScale;
        if (rawScale is List) {
          await prefs.setString(
            'gst_scale',
            rawScale.whereType<num>().map((value) => value.toString()).join(','),
          );
        }
      } catch (error) {
        debugPrint('Could not load GST scale from backend: $error');
      }
    }
    List<double> gstSlabs = rawScale is List
        ? rawScale
              .whereType<num>()
              .map((value) => value.toDouble())
              .where((value) => value >= 0 && value <= 100)
              .toList()
        : rawScale
              .toString()
              .split(',')
              .map((value) => double.tryParse(value.trim()) ?? -1.0)
              .where((value) => value >= 0.0 && value <= 100.0)
              .toList();
    if (gstSlabs.isEmpty) gstSlabs = [0.0, 5.0, 12.0, 18.0, 28.0];
    if (!gstSlabs.contains(gstPercentage)) gstSlabs.add(gstPercentage);
    gstSlabs.sort();

    if (!mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDlgState) => DefaultTabController(
          length: 4,
          child: Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Container(
              width: responsiveDialogContentWidth(context, 720),
              height: responsiveDialogContentHeight(
                context,
                640,
                reservedForChrome: 0,
              ),
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  // Dialog Header
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: AppColors.primaryLight,
                        child: Icon(
                          isEditing ? Icons.edit_note : Icons.add_business_outlined,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isEditing ? 'Edit Food Item' : 'Add New Food Item',
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                            ),
                            const Text(
                              'Configure item details, dietary & taste preferences, and badges',
                              style: TextStyle(fontSize: 12, color: Colors.grey),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Section Tabs
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const TabBar(
                      isScrollable: true,
                      labelColor: AppColors.primary,
                      unselectedLabelColor: Colors.black54,
                      indicatorColor: AppColors.primary,
                      indicatorWeight: 3,
                      tabs: [
                        Tab(icon: Icon(Icons.info_outline, size: 18), text: 'Basic Info'),
                        Tab(icon: Icon(Icons.room_service_outlined, size: 18), text: 'Dietary & Taste'),
                        Tab(icon: Icon(Icons.stars_outlined, size: 18), text: 'Food Attributes'),
                        Tab(icon: Icon(Icons.receipt_long, size: 18), text: 'Recipe & Ingredients'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Tab Content
                  Expanded(
                    child: TabBarView(
                      children: [
                        // Tab 1: Basic Information
                        SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    flex: 2,
                                    child: TextField(
                                      controller: nameController,
                                      decoration: const InputDecoration(
                                        labelText: 'Product / Dish Name *',
                                        prefixIcon: Icon(Icons.fastfood_outlined),
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    flex: 1,
                                    child: TextField(
                                      controller: priceController,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(
                                        labelText: 'Price (₹) *',
                                        prefixText: '₹ ',
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: DropdownButtonFormField<String>(
                                      value: category,
                                      items: _categories
                                          .where((c) => c != 'All')
                                          .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                                          .toList(),
                                      onChanged: (val) => setDlgState(() => category = val!),
                                      decoration: const InputDecoration(
                                        labelText: 'Category',
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: DropdownButtonFormField<double>(
                                      value: gstPercentage,
                                      items: gstSlabs
                                          .map((rate) => DropdownMenuItem(value: rate, child: Text('$rate % GST')))
                                          .toList(),
                                      onChanged: (val) => setDlgState(() => gstPercentage = val!),
                                      decoration: const InputDecoration(
                                        labelText: 'GST Tax Rate',
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: descController,
                                maxLines: 2,
                                decoration: const InputDecoration(
                                  labelText: 'Food Description (Visible to customers)',
                                  hintText: 'Brief description of ingredients, style, or preparation...',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final result = await fp.FilePicker.pickFiles(
                                    type: fp.FileType.image,
                                    withData: true,
                                  );
                                  final file = result != null && result.files.isNotEmpty
                                      ? result.files.first
                                      : null;
                                  if (file != null && file.bytes != null) {
                                    setDlgState(() => selectedImage = file);
                                  }
                                },
                                icon: const Icon(Icons.add_photo_alternate_outlined),
                                label: Text(
                                  selectedImage?.name ??
                                      (existingProduct?.imagePath == null
                                          ? 'Choose menu image'
                                          : 'Change menu image'),
                                ),
                              ),
                              if (selectedImage?.bytes != null ||
                                  (selectedImage == null &&
                                      existingProduct?.imagePath?.trim().startsWith('http') == true)) ...[
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: selectedImage?.bytes != null
                                        ? Image.memory(
                                            selectedImage!.bytes!,
                                            width: 88,
                                            height: 72,
                                            fit: BoxFit.cover,
                                          )
                                        : Image.network(
                                            existingProduct!.imagePath!.trim(),
                                            width: 88,
                                            height: 72,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) => const SizedBox(
                                              width: 88,
                                              height: 72,
                                              child: Icon(Icons.broken_image_outlined),
                                            ),
                                          ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: prepTimeController,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'Prep Time (Mins)',
                                        prefixIcon: Icon(Icons.timer_outlined),
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextField(
                                      controller: cookTimeController,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'Cook Time (Mins)',
                                        prefixIcon: Icon(Icons.outdoor_grill_outlined),
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              const Text('Food Classification', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              const SizedBox(height: 6),
                              ToggleButtons(
                                isSelected: [productType == 1, productType == 0, productType == 2, productType == 3],
                                onPressed: (index) {
                                  setDlgState(() {
                                    if (index == 0) productType = 1; // Veg
                                    if (index == 1) productType = 0; // Non-Veg
                                    if (index == 2) productType = 2; // Egg
                                    if (index == 3) {
                                      productType = 3; // Jain
                                      dietaryPreferences.add('Pure Jain');
                                    }
                                  });
                                },
                                borderRadius: BorderRadius.circular(8),
                                selectedColor: Colors.white,
                                fillColor: productType == 1
                                    ? Colors.green
                                    : (productType == 0
                                        ? Colors.red
                                        : (productType == 2 ? Colors.orange : Colors.teal)),
                                children: const [
                                  Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Row(children: [Icon(Icons.eco, size: 16), SizedBox(width: 4), Text('Veg')])),
                                  Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Row(children: [Icon(Icons.restaurant, size: 16), SizedBox(width: 4), Text('Non-Veg')])),
                                  Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Row(children: [Icon(Icons.egg, size: 16), SizedBox(width: 4), Text('Egg')])),
                                  Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Row(children: [Icon(Icons.spa, size: 16), SizedBox(width: 4), Text('Jain')])),
                                ],
                              ),
                              const SizedBox(height: 12),
                              SwitchListTile(
                                title: const Text('Available for Ordering', style: TextStyle(fontWeight: FontWeight.w600)),
                                subtitle: Text(isAvailable ? 'In stock and active on POS & Menu' : 'Marked Out of Stock'),
                                value: isAvailable,
                                onChanged: (val) => setDlgState(() => isAvailable = val),
                                activeColor: AppColors.primary,
                                contentPadding: EdgeInsets.zero,
                              ),
                            ],
                          ),
                        ),

                        // Tab 2: Dietary & Taste Preferences (Item-level Show/Hide Controls)
                        SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.blue.shade50,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: Colors.blue.shade200),
                                ),
                                child: const Row(
                                  children: [
                                    Icon(Icons.tune, color: Colors.blue, size: 20),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Show/Hide Controls: Enable ONLY the preferences applicable to this specific food item. Customers/waiters will only be shown enabled options.',
                                        style: TextStyle(fontSize: 12, color: Colors.blueGrey),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),

                              // Dietary Preferences
                              const Text('Dietary Preferences', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                              const SizedBox(height: 8),
                              _buildPreferenceToggleCard(
                                title: 'Pure Jain',
                                description: 'Made strictly with no root vegetables (potato, onion, garlic).',
                                icon: Icons.spa,
                                iconColor: Colors.green,
                                isEnabled: dietaryPreferences.contains('Pure Jain'),
                                onToggle: (enabled) {
                                  setDlgState(() {
                                    if (enabled) {
                                      dietaryPreferences.add('Pure Jain');
                                    } else {
                                      dietaryPreferences.remove('Pure Jain');
                                    }
                                  });
                                },
                              ),
                              const SizedBox(height: 8),
                              _buildPreferenceToggleCard(
                                title: 'Semi Jain',
                                description: 'Prepared with partial Jain considerations as per guest request.',
                                icon: Icons.eco,
                                iconColor: Colors.teal,
                                isEnabled: dietaryPreferences.contains('Semi Jain'),
                                onToggle: (enabled) {
                                  setDlgState(() {
                                    if (enabled) {
                                      dietaryPreferences.add('Semi Jain');
                                    } else {
                                      dietaryPreferences.remove('Semi Jain');
                                    }
                                  });
                                },
                              ),
                              const Divider(height: 28),

                              // Taste Preferences
                              const Text('Taste Profile Preferences', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                              const SizedBox(height: 8),
                              _buildPreferenceToggleCard(
                                title: 'Sweet',
                                description: 'Sweet taste profile or customizable sweetness level.',
                                icon: Icons.cake_outlined,
                                iconColor: Colors.pink,
                                isEnabled: tastePreferences.contains('Sweet'),
                                onToggle: (enabled) {
                                  setDlgState(() {
                                    if (enabled) {
                                      tastePreferences.add('Sweet');
                                    } else {
                                      tastePreferences.remove('Sweet');
                                    }
                                  });
                                },
                              ),
                              const SizedBox(height: 8),
                              _buildPreferenceToggleCard(
                                title: 'Spicy',
                                description: 'Offers spicy flavor seasoning or spice adjustment.',
                                icon: Icons.whatshot,
                                iconColor: Colors.deepOrange,
                                isEnabled: tastePreferences.contains('Spicy'),
                                onToggle: (enabled) {
                                  setDlgState(() {
                                    if (enabled) {
                                      tastePreferences.add('Spicy');
                                    } else {
                                      tastePreferences.remove('Spicy');
                                    }
                                  });
                                },
                              ),
                              const SizedBox(height: 8),
                              _buildPreferenceToggleCard(
                                title: 'Extra Spicy',
                                description: 'Allows request for extreme/extra spicy preparation.',
                                icon: Icons.local_fire_department,
                                iconColor: Colors.red,
                                isEnabled: tastePreferences.contains('Extra Spicy'),
                                onToggle: (enabled) {
                                  setDlgState(() {
                                    if (enabled) {
                                      tastePreferences.add('Extra Spicy');
                                    } else {
                                      tastePreferences.remove('Extra Spicy');
                                    }
                                  });
                                },
                              ),
                            ],
                          ),
                        ),

                        // Tab 3: Food Attributes & Badges (Item-level Show/Hide Controls)
                        SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Highlight Badges & Marketing Tags',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                              ),
                              const Text(
                                'Select badges to display on POS, waiter screens, and digital menus.',
                                style: TextStyle(fontSize: 12, color: Colors.grey),
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  _buildAttributeFilterChip(
                                    label: "Chef's Special",
                                    icon: Icons.star_rounded,
                                    color: Colors.amber.shade800,
                                    isSelected: attributes.contains("Chef's Special"),
                                    onChanged: (sel) => setDlgState(() => sel ? attributes.add("Chef's Special") : attributes.remove("Chef's Special")),
                                  ),
                                  _buildAttributeFilterChip(
                                    label: "Bestseller",
                                    icon: Icons.trending_up,
                                    color: Colors.deepOrange,
                                    isSelected: attributes.contains("Bestseller"),
                                    onChanged: (sel) => setDlgState(() => sel ? attributes.add("Bestseller") : attributes.remove("Bestseller")),
                                  ),
                                  _buildAttributeFilterChip(
                                    label: "Recommended",
                                    icon: Icons.thumb_up_alt_outlined,
                                    color: AppColors.primary,
                                    isSelected: attributes.contains("Recommended"),
                                    onChanged: (sel) => setDlgState(() => sel ? attributes.add("Recommended") : attributes.remove("Recommended")),
                                  ),
                                  _buildAttributeFilterChip(
                                    label: "New",
                                    icon: Icons.auto_awesome,
                                    color: Colors.cyan.shade700,
                                    isSelected: attributes.contains("New"),
                                    onChanged: (sel) => setDlgState(() => sel ? attributes.add("New") : attributes.remove("New")),
                                  ),
                                  _buildAttributeFilterChip(
                                    label: "Popular",
                                    icon: Icons.favorite,
                                    color: Colors.pink,
                                    isSelected: attributes.contains("Popular"),
                                    onChanged: (sel) => setDlgState(() => sel ? attributes.add("Popular") : attributes.remove("Popular")),
                                  ),
                                  _buildAttributeFilterChip(
                                    label: "Healthy",
                                    icon: Icons.health_and_safety_outlined,
                                    color: Colors.green,
                                    isSelected: attributes.contains("Healthy"),
                                    onChanged: (sel) => setDlgState(() => sel ? attributes.add("Healthy") : attributes.remove("Healthy")),
                                  ),
                                  _buildAttributeFilterChip(
                                    label: "Vegan",
                                    icon: Icons.grass,
                                    color: Colors.green.shade800,
                                    isSelected: attributes.contains("Vegan"),
                                    onChanged: (sel) => setDlgState(() => sel ? attributes.add("Vegan") : attributes.remove("Vegan")),
                                  ),
                                  _buildAttributeFilterChip(
                                    label: "Gluten-Free",
                                    icon: Icons.grain,
                                    color: Colors.brown,
                                    isSelected: attributes.contains("Gluten-Free"),
                                    onChanged: (sel) => setDlgState(() => sel ? attributes.add("Gluten-Free") : attributes.remove("Gluten-Free")),
                                  ),
                                  _buildAttributeFilterChip(
                                    label: "Contains Dairy",
                                    icon: Icons.water_drop_outlined,
                                    color: Colors.blue,
                                    isSelected: attributes.contains("Contains Dairy"),
                                    onChanged: (sel) => setDlgState(() => sel ? attributes.add("Contains Dairy") : attributes.remove("Contains Dairy")),
                                  ),
                                  _buildAttributeFilterChip(
                                    label: "Contains Nuts",
                                    icon: Icons.cookie_outlined,
                                    color: Colors.brown.shade700,
                                    isSelected: attributes.contains("Contains Nuts"),
                                    onChanged: (sel) => setDlgState(() => sel ? attributes.add("Contains Nuts") : attributes.remove("Contains Nuts")),
                                  ),
                                ],
                              ),
                              const Divider(height: 32),
                              const Text('Custom Dietary / Allergy Notes', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                              const SizedBox(height: 6),
                              TextField(
                                controller: customNotesController,
                                decoration: const InputDecoration(
                                  labelText: 'Custom Notes (e.g. "Low Sodium", "Nut-Free recipe")',
                                  hintText: 'Add specific notes visible to customer/staff...',
                                  prefixIcon: Icon(Icons.notes),
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Tab 4: Recipe Ingredients & Steps
                        SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('Linked Inventory Ingredients', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                  TextButton.icon(
                                    icon: const Icon(Icons.settings, size: 16),
                                    label: const Text('Manage Stock Ingredients', style: TextStyle(fontSize: 12)),
                                    onPressed: () async {
                                      await _showIngredientsManager();
                                      final db = await DatabaseHelper.instance.database;
                                      final newIngs = await db.query('inventory', orderBy: 'item_name ASC');
                                      setDlgState(() {
                                        ingredients = newIngs;
                                      });
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Expanded(
                                    flex: 2,
                                    child: DropdownButtonFormField<int>(
                                      value: selectedIngredientId,
                                      hint: const Text('Select Raw Material'),
                                      isExpanded: true,
                                      items: ingredients.map((ing) {
                                        return DropdownMenuItem<int>(
                                          value: ing['id'] as int,
                                          child: Text('${ing['item_name']} (${ing['unit']})'),
                                        );
                                      }).toList(),
                                      onChanged: (val) => setDlgState(() => selectedIngredientId = val),
                                      decoration: const InputDecoration(
                                        labelText: 'Ingredient',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 1,
                                    child: TextField(
                                      controller: recipeQtyController,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(
                                        labelText: 'Qty Used',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    icon: const Icon(Icons.add_circle, color: AppColors.primary, size: 32),
                                    onPressed: () {
                                      final qty = double.tryParse(recipeQtyController.text.trim()) ?? 0.0;
                                      if (selectedIngredientId != null && qty > 0) {
                                        final matched = ingredients.firstWhere((i) => i['id'] == selectedIngredientId);
                                        setDlgState(() {
                                          localRecipe.add({
                                            'ingredient_id': selectedIngredientId,
                                            'ingredient_name': matched['name'],
                                            'quantity_used': qty,
                                            'unit': matched['unit'],
                                          });
                                          selectedIngredientId = null;
                                          recipeQtyController.clear();
                                        });
                                      }
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              if (localRecipe.isNotEmpty)
                                ...localRecipe.asMap().entries.map((entry) {
                                  final rItem = entry.value;
                                  return Card(
                                    margin: const EdgeInsets.only(bottom: 4),
                                    child: ListTile(
                                      dense: true,
                                      title: Text(rItem['ingredient_name']),
                                      subtitle: Text('${rItem['quantity_used']} ${rItem['unit']} per serving'),
                                      trailing: IconButton(
                                        icon: const Icon(Icons.remove_circle_outline, color: Colors.red, size: 20),
                                        onPressed: () => setDlgState(() => localRecipe.removeAt(entry.key)),
                                      ),
                                    ),
                                  );
                                }),
                              const Divider(height: 24),
                              const Text('Step-by-Step Cooking Instructions', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: stepController,
                                      decoration: const InputDecoration(
                                        labelText: 'Enter instruction step',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    icon: const Icon(Icons.add_circle, color: AppColors.primary, size: 32),
                                    onPressed: () {
                                      final val = stepController.text.trim();
                                      if (val.isNotEmpty) {
                                        setDlgState(() {
                                          localSteps.add(val);
                                          stepController.clear();
                                        });
                                      }
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              if (localSteps.isEmpty)
                                const Text('No cooking steps defined.', style: TextStyle(color: Colors.grey, fontSize: 12))
                              else
                                ...localSteps.asMap().entries.map((entry) {
                                  return ListTile(
                                    dense: true,
                                    leading: CircleAvatar(
                                      radius: 10,
                                      backgroundColor: AppColors.primaryLight,
                                      child: Text('${entry.key + 1}', style: const TextStyle(fontSize: 10, color: AppColors.primary)),
                                    ),
                                    title: Text(entry.value),
                                    trailing: IconButton(
                                      icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                                      onPressed: () => setDlgState(() => localSteps.removeAt(entry.key)),
                                    ),
                                  );
                                }),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Actions
                  const Divider(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.save, size: 18),
                        label: Text(isEditing ? 'Save Changes' : 'Add Food Item'),
                        onPressed: () async {
                          final name = nameController.text.trim();
                          final price = double.tryParse(priceController.text.trim()) ?? 0.0;
                          final desc = descController.text.trim();

                          if (name.isEmpty || price <= 0) {

                            return;
                          }

                          final allIngredientsList = {...ingredientsList};
                          for (var rItem in localRecipe) {
                            allIngredientsList.add(rItem['ingredient_name'] as String);
                          }

                          if (kIsWeb) {
                            final apiData = <String, dynamic>{
                              'name': name,
                              'price': price,
                              'description': desc,
                              'ingredients': allIngredientsList.join(','),
                              'category': category,
                              'is_veg': productType,
                              'is_available': isAvailable,
                              // Keep the stored image when editing other fields.
                              'imagePath': existingProduct?.imagePath,
                              'restaurantId': DatabaseHelper.currentRestaurantId,
                              'recipeSteps': localSteps.join('\n'),
                              'prepTime': int.tryParse(prepTimeController.text.trim()) ?? 5,
                              'cookTime': int.tryParse(cookTimeController.text.trim()) ?? 10,
                              'gstPercentage': gstPercentage,
                              'dietaryPreferences': jsonEncode(dietaryPreferences.toList()),
                              'tastePreferences': jsonEncode(tastePreferences.toList()),
                              'attributes': jsonEncode(attributes.toList()),
                              'customDietaryNotes': customNotesController.text.trim(),
                            };

                            final api = const BackendApiClient();
                            if (isEditing && existingProduct.id != null) {
                              await api.putJson(
                                '/api/v1/products/${existingProduct.id}',
                                apiData,
                              );
                              if (selectedImage != null) {
                                await api.postMultipartJson(
                                  '/api/v1/products/${existingProduct.id}/image',
                                  const {},
                                  fileField: 'image',
                                  fileBytes: selectedImage!.bytes!,
                                  fileName: selectedImage!.name,
                                  includeJsonPart: false,
                                );
                              }
                            } else {
                              if (selectedImage == null) {
                                await api.postJson('/api/v1/products', apiData);
                              } else {
                                await api.postMultipartJson(
                                  '/api/v1/products',
                                  apiData,
                                  fileField: 'image',
                                  fileBytes: selectedImage!.bytes!,
                                  fileName: selectedImage!.name,
                                );
                              }
                            }
                          } else {
                            final localData = <String, dynamic>{
                              'name': name,
                              'price': price,
                              'description': desc,
                              'ingredients': allIngredientsList.join(','),
                              'category': category,
                              'is_veg': productType,
                              'is_available': isAvailable ? 1 : 0,
                              if (selectedImage?.path != null)
                                'image_path': selectedImage!.path,
                              'restaurant_id': DatabaseHelper.currentRestaurantId,
                              'recipe_steps': localSteps.join('\n'),
                              'prep_time': int.tryParse(prepTimeController.text.trim()) ?? 5,
                              'cook_time': int.tryParse(cookTimeController.text.trim()) ?? 10,
                              'gst_percentage': gstPercentage,
                              'dietary_preferences': jsonEncode(dietaryPreferences.toList()),
                              'taste_preferences': jsonEncode(tastePreferences.toList()),
                              'attributes': jsonEncode(attributes.toList()),
                              'custom_dietary_notes': customNotesController.text.trim(),
                            };

                            final localDb = db!;
                            int productId;
                            if (isEditing && existingProduct.id != null) {
                              productId = existingProduct.id!;
                              await localDb.update(
                                'products',
                                localData,
                                where: 'id = ?',
                                whereArgs: [productId],
                              );
                            } else {
                              productId = await localDb.insert('products', localData);
                            }

                            await localDb.delete(
                              'recipes',
                              where: 'product_id = ?',
                              whereArgs: [productId],
                            );

                            for (var rItem in localRecipe) {
                              await localDb.insert('recipes', {
                                'product_id': productId,
                                'ingredient_id': rItem['ingredient_id'],
                                'quantity_used': rItem['quantity_used'],
                              });
                            }
                          }
                          Navigator.pop(context);
                          _loadProducts();

                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPreferenceToggleCard({
    required String title,
    required String description,
    required IconData icon,
    required Color iconColor,
    required bool isEnabled,
    required ValueChanged<bool> onToggle,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: isEnabled ? iconColor.withAlpha(20) : Colors.grey.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isEnabled ? iconColor : Colors.grey.shade300,
          width: isEnabled ? 1.5 : 1,
        ),
      ),
      child: SwitchListTile(
        secondary: CircleAvatar(
          backgroundColor: iconColor.withAlpha(35),
          child: Icon(icon, color: iconColor, size: 20),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(description, style: const TextStyle(fontSize: 12)),
        value: isEnabled,
        onChanged: onToggle,
        activeColor: iconColor,
      ),
    );
  }

  Widget _buildAttributeFilterChip({
    required String label,
    required IconData icon,
    required Color color,
    required bool isSelected,
    required ValueChanged<bool> onChanged,
  }) {
    return FilterChip(
      selected: isSelected,
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: isSelected ? Colors.white : color),
          const SizedBox(width: 4),
          Text(label),
        ],
      ),
      selectedColor: color,
      backgroundColor: Colors.white,
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : Colors.black87,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12,
      ),
      side: BorderSide(color: isSelected ? color : Colors.grey.shade300),
      onSelected: onChanged,
    );
  }

  Future<void> _showIngredientsManager() async {
    final nameController = TextEditingController();
    final unitController = TextEditingController();
    List<Map<String, dynamic>> ingredients = [];

    await showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setIngState) {
          void loadIngs() async {
            try {
              if (await ApiMode.useBackendApi()) {
                final branchId = DatabaseHelper.currentRestaurantId ?? 1;
                final response = await const BackendApiClient().getJson(
                  '/api/v1/inventory?restaurantId=$branchId',
                );
                if (response is! List) {
                  throw const FormatException('Unexpected inventory response');
                }
                final rows = response.whereType<Map>().map((item) {
                  final row = Map<String, dynamic>.from(item);
                  return {
                    ...row,
                    'item_name': row['itemName'] ?? row['item_name'] ?? '',
                    'unit': row['unit'] ?? '',
                  };
                }).toList();
                if (context.mounted) setIngState(() => ingredients = rows);
              } else {
                final db = await DatabaseHelper.instance.database;
                final res = await db.query(
                  'inventory',
                  where: 'restaurant_id = ?',
                  whereArgs: [DatabaseHelper.currentRestaurantId],
                  orderBy: 'item_name ASC',
                );
                if (context.mounted) setIngState(() => ingredients = res);
              }
            } catch (error) {
              debugPrint('Could not load stock ingredients: $error');
            }
          }

          if (ingredients.isEmpty) loadIngs();

          return AlertDialog(
            title: const Text('Manage Stock Ingredients'),
            content: SizedBox(
              width: responsiveDialogContentWidth(context, 450),
              height: responsiveDialogContentHeight(context, 400),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: nameController,
                          decoration: const InputDecoration(labelText: 'Ingredient Name (e.g. Cheese)'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 1,
                        child: TextField(
                          controller: unitController,
                          decoration: const InputDecoration(labelText: 'Unit (kg, g, L)'),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add_circle, color: AppColors.primary),
                        onPressed: () async {
                          final name = nameController.text.trim();
                          if (name.isNotEmpty) {
                            final unit = unitController.text.trim();
                            if (await ApiMode.useBackendApi()) {
                              await const BackendApiClient().postJson(
                                '/api/v1/inventory',
                                {
                                  'itemName': name,
                                  'unit': unit.isEmpty ? 'unit' : unit,
                                  'currentStock': 0,
                                  'lowStockThreshold': 0,
                                  'restaurantId':
                                      DatabaseHelper.currentRestaurantId ?? 1,
                                },
                              );
                            } else {
                              final db = await DatabaseHelper.instance.database;
                              await db.insert('inventory', {
                                'item_name': name,
                                'unit': unit,
                                'stock_quantity': 0.0,
                                'restaurant_id':
                                    DatabaseHelper.currentRestaurantId,
                              });
                            }
                            nameController.clear();
                            unitController.clear();
                            loadIngs();
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ListView.builder(
                      itemCount: ingredients.length,
                      itemBuilder: (context, index) {
                        final ing = ingredients[index];
                        return ListTile(
                          title: Text(ing['item_name'] as String),
                          subtitle: Text('Unit: ${ing['unit']}'),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.red),
                            onPressed: () async {
                              if (await ApiMode.useBackendApi()) {
                                await const BackendApiClient().delete(
                                  '/api/v1/inventory/${ing['id']}',
                                );
                              } else {
                                final db = await DatabaseHelper.instance.database;
                                await db.delete(
                                  'inventory',
                                  where: 'id = ?',
                                  whereArgs: [ing['id']],
                                );
                              }
                              loadIngs();
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showCategoryManager() {
    final catController = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setCatState) => AlertDialog(
          title: const Text('Manage Categories'),
          content: SizedBox(
            width: responsiveDialogContentWidth(context, 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: catController,
                        decoration: const InputDecoration(labelText: 'New Category Name'),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_circle, color: AppColors.primary),
                      onPressed: () async {
                        final name = catController.text.trim();
                        if (name.isEmpty) {
                          AppFeedback.showSnackBar(context, 
                            const SnackBar(
                              content: Text('Enter a category name first'),
                            ),
                          );
                          return;
                        }
                        try {
                          if (await ApiMode.useBackendApi()) {
                            await const BackendApiClient().postJson(
                              '/api/v1/categories',
                              {'name': name},
                            );
                          } else {
                            final db = await DatabaseHelper.instance.database;
                            await db.insert('categories', {
                              'name': name,
                              'restaurant_id': DatabaseHelper.currentRestaurantId,
                            });
                          }
                          catController.clear();
                          await _loadCategories();
                          if (context.mounted) {
                            setCatState(() {});
                            AppFeedback.showSnackBar(context, 
                              SnackBar(content: Text('Category "$name" added')),
                            );
                          }
                        } catch (e) {
                          if (context.mounted) {
                            AppFeedback.showSnackBar(context, 
                              SnackBar(content: Text('Could not add category: $e')),
                            );
                          }
                        }
                      },
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.storefront_outlined),
                    label: const Text('Branch availability'),
                    onPressed: () => _showBranchAvailability(),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 300,
                  child: ReorderableListView.builder(
                    itemCount: _categoryRecords.length,
                    onReorder: (oldIndex, newIndex) async {
                      if (newIndex > oldIndex) newIndex--;
                      final reordered = List<Map<String, dynamic>>.from(_categoryRecords);
                      final moved = reordered.removeAt(oldIndex);
                      reordered.insert(newIndex, moved);
                      try {
                        if (await ApiMode.useBackendApi()) {
                          await const BackendApiClient().putJson('/api/v1/categories/reorder', {
                            'items': reordered.asMap().entries.map((entry) => {
                              'id': entry.value['id'],
                              'sortOrder': entry.key,
                            }).toList(),
                          });
                        } else {
                          throw StateError('Category ordering requires the backend API.');
                        }
                        await _loadCategories();
                        setCatState(() {});
                      } catch (e) {
                        if (context.mounted) AppFeedback.showSnackBar(context, SnackBar(content: Text('Could not reorder categories: $e')));
                      }
                    },
                    itemBuilder: (context, index) {
                      final category = _categoryRecords[index];
                      final id = (category['id'] as num?)?.toInt();
                      final name = category['name']?.toString() ?? '';
                      return ListTile(
                        key: ValueKey(id ?? 'category-$index'),
                        dense: true,
                        title: Text(name),
                        trailing: Wrap(
                          children: [
                            Switch(
                              value: category['active'] == true || category['is_active'] == true || category['is_active'] == 1,
                              onChanged: id == null ? null : (active) async {
                                try {
                                  if (await ApiMode.useBackendApi()) {
                                    await const BackendApiClient().putJson('/api/v1/categories/$id', {'name': name, 'active': active});
                                  } else {
                                    throw StateError('Category status requires the backend API.');
                                  }
                                  await _loadCategories();
                                  setCatState(() {});
                                } catch (e) {
                                  if (context.mounted) AppFeedback.showSnackBar(context, SnackBar(content: Text('Could not update category status: $e')));
                                }
                              },
                            ),
                            IconButton(
                              tooltip: 'Edit category',
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: id == null ? null : () async {
                                final editController = TextEditingController(text: name);
                                final updatedName = await showDialog<String>(
                                  context: context,
                                  builder: (editContext) => AlertDialog(
                                    title: const Text('Edit category'),
                                    content: TextField(
                                      controller: editController,
                                      autofocus: true,
                                      decoration: const InputDecoration(labelText: 'Category name'),
                                    ),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(editContext), child: const Text('Cancel')),
                                      ElevatedButton(onPressed: () => Navigator.pop(editContext, editController.text.trim()), child: const Text('Save')),
                                    ],
                                  ),
                                );
                                if (updatedName == null || updatedName.isEmpty) return;
                                try {
                                  if (await ApiMode.useBackendApi()) {
                                    await const BackendApiClient().putJson('/api/v1/categories/$id', {'name': updatedName});
                                  } else {
                                    final db = await DatabaseHelper.instance.database;
                                    await db.update('categories', {'name': updatedName}, where: 'id = ?', whereArgs: [id]);
                                  }
                                  await _loadCategories();
                                  await _loadProducts();
                                  setCatState(() {});
                                } catch (e) {
                                  if (context.mounted) AppFeedback.showSnackBar(context, SnackBar(content: Text('Could not update category: $e')));
                                }
                              },
                            ),
                            ReorderableDragStartListener(index: index, child: const Icon(Icons.drag_handle)),
                            IconButton(
                              tooltip: 'Delete category',
                              icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                              onPressed: id == null ? null : () async {
                                try {
                                  if (await ApiMode.useBackendApi()) {
                                    await const BackendApiClient().delete('/api/v1/categories/$id');
                                  } else {
                                    final db = await DatabaseHelper.instance.database;
                                    await db.delete('categories', where: 'id = ?', whereArgs: [id]);
                                  }
                                  await _loadCategories();
                                  await _loadProducts();
                                  setCatState(() {});
                                } catch (e) {
                                  if (context.mounted) AppFeedback.showSnackBar(context, SnackBar(content: Text('Could not delete category: $e')));
                                }
                              },
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showBranchAvailability() async {
    final branchId = DatabaseHelper.currentRestaurantId ?? 1;
    try {
      final response = await const BackendApiClient().getJson(
        '/api/v1/branches/$branchId/availability',
      );
      if (response is! List || !mounted) {
        throw const FormatException('Unexpected branch availability response');
      }
      final rows = response.whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item)).toList();
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('Branch product availability'),
            content: SizedBox(
              width: responsiveDialogContentWidth(context, 480),
              height: responsiveDialogContentHeight(context, 420),
              child: ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  final priceController = TextEditingController(
                    text: row['priceOverride']?.toString() ?? '',
                  );
                  return ListTile(
                    title: Text(row['name']?.toString() ?? 'Product'),
                    subtitle: SizedBox(
                      width: 110,
                      child: TextField(
                        controller: priceController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: 'Price override',
                          hintText: row['price']?.toString(),
                        ),
                        onChanged: (value) => row['priceOverride'] = value.trim().isEmpty
                            ? null : num.tryParse(value),
                      ),
                    ),
                    trailing: Switch(
                      value: row['isAvailable'] == true,
                      onChanged: (value) => setDialogState(() => row['isAvailable'] = value),
                    ),
                  );
                },
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  try {
                    await const BackendApiClient().putJson(
                      '/api/v1/branches/$branchId/availability',
                      {'items': rows.map((row) => {
                        'productId': row['productId'],
                        'isAvailable': row['isAvailable'] == true,
                        'priceOverride': row['priceOverride'],
                      }).toList()},
                    );
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                    if (mounted) {
                      AppFeedback.showSnackBar(context, 
                      const SnackBar(content: Text('Branch menu availability saved')),
                    );
                    }
                  } catch (e) {
                    if (dialogContext.mounted) {
                      AppFeedback.showSnackBar(dialogContext, 
                      SnackBar(content: Text('Could not save branch availability: $e')),
                    );
                    }
                  }
                },
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        AppFeedback.showSnackBar(context, 
        SnackBar(content: Text('Could not load branch availability: $e')),
      );
      }
    }
  }

  void _confirmDelete(int? id, String name) {
    if (id == null) return;

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirm Delete'),
        content: Text('Are you sure you want to delete product "$name"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              try {
                if (kIsWeb) {
                  await const BackendApiClient().delete('/api/v1/products/$id');
                } else {
                  final db = await DatabaseHelper.instance.database;
                  await db.delete(
                    'products',
                    where: 'id = ?',
                    whereArgs: [id],
                  );
                }

                if (!mounted) return;
                Navigator.pop(dialogContext);
                await _loadProducts();

                if (!mounted) return;
                AppFeedback.showSnackBar(context, 
                  SnackBar(content: Text('"$name" deleted successfully')),
                );
              } catch (e) {
                if (!mounted) return;
                AppFeedback.showSnackBar(context, 
                  SnackBar(content: Text('Could not delete "$name": $e')),
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
  Future<void> _toggleProductAvailability(ProductModel product) async {
    if (product.id == null) return;

    final newStatus = !product.isAvailable;

    try {
      if (kIsWeb) {
        await const BackendApiClient().patchJson(
          '/api/v1/products/${product.id}/availability',
          {
            'is_available': newStatus,
          },
        );
      } else {
        final db = await DatabaseHelper.instance.database;
        await db.update(
          'products',
          {'is_available': newStatus ? 1 : 0},
          where: 'id = ?',
          whereArgs: [product.id],
        );
      }

      if (!mounted) return;

      AppFeedback.showSnackBar(context, 
        SnackBar(
          content: Text(
            newStatus
                ? '${product.name} is now In Stock'
                : '${product.name} is now Sold Out',
          ),
          duration: const Duration(seconds: 2),
        ),
      );

      await _loadProducts();
    } catch (e) {
      if (!mounted) return;
      AppFeedback.showSnackBar(context, 
        SnackBar(content: Text('Could not update availability: $e')),
      );
    }
  }
  void _showProductDetails(ProductModel product) {
    Color typeColor = Colors.red;
    String typeLabel = 'Non-Veg';
    if (product.isVeg == 1) {
      typeColor = Colors.green;
      typeLabel = 'Pure Veg';
    } else if (product.isVeg == 2) {
      typeColor = Colors.orange;
      typeLabel = 'Contains Egg';
    } else if (product.isVeg == 3) {
      typeColor = Colors.blue;
      typeLabel = 'Jain Friendly';
    }

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                border: Border.all(color: typeColor.withOpacity(0.4), width: 1.5),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: typeColor, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                product.name,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '₹${product.price.toStringAsFixed(2)}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: AppColors.primary),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: product.isAvailable ? Colors.green.shade50 : Colors.red.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: product.isAvailable ? Colors.green.shade300 : Colors.red.shade300,
                      ),
                    ),
                    child: Text(
                      product.isAvailable ? 'IN STOCK' : 'OUT OF STOCK',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: product.isAvailable ? Colors.green.shade800 : Colors.red.shade800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text('Category: ', style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
                  Text(product.category, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  const Spacer(),
                  Text('GST: ', style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
                  Text('${product.gstPercentage}%', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text('Diet Type: ', style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
                  Text(typeLabel, style: TextStyle(color: typeColor, fontWeight: FontWeight.bold, fontSize: 13)),
                ],
              ),
              if (product.description != null && product.description!.trim().isNotEmpty) ...[
                const Divider(height: 20),
                const Text('Description', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 4),
                Text(product.description!, style: TextStyle(color: Colors.grey.shade700, fontSize: 13)),
              ],
              if (product.ingredients != null && product.ingredients!.trim().isNotEmpty) ...[
                const Divider(height: 20),
                const Text('Ingredients', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 4),
                Text(product.ingredients!, style: TextStyle(color: Colors.grey.shade700, fontSize: 13)),
              ],
              if (product.hasAttributes || product.hasPreferences) ...[
                const Divider(height: 20),
                const Text('Attributes & Preferences', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 6),
                FoodAttributesBadge(product: product, compact: false),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.menu_book, size: 16),
            label: const Text('Recipe'),
            onPressed: () async {
              Navigator.pop(context);
              final result = await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => RecipeManagementScreen(product: product.toMap()),
                ),
              );
              if (result == true) _loadProducts();
            },
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
            icon: const Icon(Icons.edit, size: 16),
            label: const Text('Edit Product'),
            onPressed: () {
              Navigator.pop(context);
              _showProductDialog(product);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildProductCard(ProductModel product) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isAvailable = product.isAvailable;

    Color typeColor = Colors.red;
    if (product.isVeg == 1) {
      typeColor = Colors.green;
    } else if (product.isVeg == 2) {
      typeColor = Colors.orange;
    } else if (product.isVeg == 3) {
      typeColor = Colors.blue;
    }

    return Card(
      elevation: 0,
      color: isDark ? const Color(0xFF1E1E24) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark ? Colors.grey.shade800 : Colors.grey.shade100,
          width: 1.5,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Opacity(
        opacity: isAvailable ? 1.0 : 0.5,
        child: InkWell(
          onTap: () => _showProductDialog(product),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(12.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            border: Border.all(color: typeColor.withOpacity(0.4), width: 1.5),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: typeColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.info_outline, color: Colors.grey, size: 18),
                              onPressed: () => _showProductDetails(product),
                              constraints: const BoxConstraints(),
                              padding: EdgeInsets.zero,
                              tooltip: 'Product Details',
                            ),
                            const SizedBox(width: 4),
                            PopupMenuButton<String>(
                              icon: const Icon(Icons.more_vert, color: Colors.grey, size: 18),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              tooltip: 'Product Actions',
                              onSelected: (val) async {
                                if (val == 'edit') {
                                  _showProductDialog(product);
                                } else if (val == 'recipe') {
                                  final result = await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => RecipeManagementScreen(product: product.toMap()),
                                    ),
                                  );
                                  if (result == true) _loadProducts();
                                } else if (val == 'toggle_stock') {
                                  await _toggleProductAvailability(product);
                                } else if (val == 'delete') {
                                  _confirmDelete(product.id, product.name);
                                }
                              },
                              itemBuilder: (context) => [
                                const PopupMenuItem(
                                  value: 'edit',
                                  child: Row(
                                    children: [
                                      Icon(Icons.edit_outlined, size: 18, color: Colors.blue),
                                      SizedBox(width: 8),
                                      Text('Edit Product'),
                                    ],
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'recipe',
                                  child: Row(
                                    children: [
                                      Icon(Icons.menu_book, size: 18, color: Colors.orange),
                                      SizedBox(width: 8),
                                      Text('Manage Recipe'),
                                    ],
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'toggle_stock',
                                  child: Row(
                                    children: [
                                      Icon(
                                        product.isAvailable ? Icons.remove_shopping_cart : Icons.add_shopping_cart,
                                        size: 18,
                                        color: product.isAvailable ? Colors.amber.shade800 : Colors.green,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(product.isAvailable ? 'Mark Out of Stock' : 'Mark In Stock'),
                                    ],
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: Row(
                                    children: [
                                      Icon(Icons.delete_outline, size: 18, color: Colors.red),
                                      SizedBox(width: 8),
                                      Text('Delete Product'),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: product.imagePath != null &&
                              product.imagePath!.trim().startsWith('http')
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.network(
                                product.imagePath!.trim(),
                                width: 100,
                                height: 86,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    _productImagePlaceholder(product, isDark),
                              ),
                            )
                          : _productImagePlaceholder(product, isDark),
                    ),
                    const SizedBox(height: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product.name,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: isDark ? Colors.white : Colors.grey.shade800,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (product.hasAttributes || product.hasPreferences) ...[
                          const SizedBox(height: 3),
                          FoodAttributesBadge(product: product, compact: true, maxVisible: 2),
                        ],
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '₹${product.price.toStringAsFixed(2)}',
                              style: const TextStyle(
                                color: AppColors.primary,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                product.category,
                                style: const TextStyle(color: AppColors.primary, fontSize: 8, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (!isAvailable)
                Container(
                  color: Colors.black.withOpacity(0.05),
                  alignment: Alignment.center,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.red.shade600,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'SOLD OUT',
                      style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _productImagePlaceholder(ProductModel product, bool isDark) {
    return Container(
      width: 86,
      height: 86,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isDark
            ? Colors.grey.shade800.withOpacity(0.5)
            : AppColors.primaryLight.withOpacity(0.5),
        shape: BoxShape.circle,
      ),
      child: Icon(
        product.isVeg == 1 ? Icons.local_pizza : Icons.lunch_dining,
        size: 36,
        color: AppColors.primaryMaterialColor[300]!,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredProducts;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Food Products & Preferences'),
        actions: [
          DropdownButton<String>(
            value: _selectedCategory,
            underline: const SizedBox(),
            items: _categories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
            onChanged: (val) {
              if (val == null) return;
              setState(() {
                _selectedCategory = val;
                _isLoading = true;
              });
              _loadProducts();
            },
          ),
          IconButton(
            icon: const Icon(Icons.category_outlined),
            onPressed: _showCategoryManager,
          ),
          IconButton(
            onPressed: () async {
              await _showIngredientsManager();
            },
            icon: const Icon(Icons.inventory),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          // Search and Summary Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: Colors.grey.shade50,
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: 'Search food item by name, category, or attribute...',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      filled: true,
                      fillColor: Colors.white,
                    ),
                    onChanged: (val) => setState(() => _searchQuery = val),
                  ),
                ),
                const SizedBox(width: 16),
                Text(
                  '${filtered.length} Items',
                  style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.grey),
                ),
              ],
            ),
          ),

          // Product List
          Expanded(
            child: _isLoading
                ? const AppPageSkeleton(type: AppSkeletonType.grid)
                : filtered.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.fastfood_outlined, size: 64, color: Colors.grey.shade300),
                            const SizedBox(height: 12),
                            Text(
                              _searchQuery.isNotEmpty ? 'No products match your search' : 'No products found',
                              style: const TextStyle(fontSize: 16, color: Colors.grey),
                            ),
                          ],
                        ),
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.all(16),
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                          childAspectRatio: 0.82,
                        ),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final product = filtered[index];
                          return _buildProductCard(product);
                        },
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showProductDialog(),
        icon: const Icon(Icons.add),
        label: const Text('Add Food Item'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
    );
  }
}











