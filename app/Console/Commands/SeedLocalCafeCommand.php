<?php

namespace App\Console\Commands;

use App\Models\Company;
use App\Models\User;
use App\Models\Warehouse;
use App\Services\Platform\CompanySetupService;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Seeds a local-only demo Cafe & Bakery company with 50 menu products so local
 * Web and Mobile POS testing has a realistic multi-category catalog without
 * touching online/production databases.
 */
class SeedLocalCafeCommand extends Command
{
    protected $signature = 'dk:seed-local-cafe {--no-switch : Do not change existing default company for admin users}';

    protected $description = 'Create a local-only Cafe & Bakery company with 6 categories and 50 POS products (local env only)';

    private const COMPANY_CODE = 'LOCAL_ARTISAN_CAFE';

    public function handle(CompanySetupService $setupService): int
    {
        if (!app()->environment('local')) {
            $this->error('Aborted: dk:seed-local-cafe is strictly restricted to APP_ENV=local.');
            return self::FAILURE;
        }

        $actor = User::query()
            ->where('is_active', true)
            ->where('role_id', 1)
            ->orderByRaw("CASE WHEN email = 'admin@gmail.com' THEN 0 ELSE 1 END")
            ->orderBy('id')
            ->first();

        if (!$actor) {
            $this->error('No active Role-1 admin user found in local database.');
            return self::FAILURE;
        }

        $company = Company::query()->where('code', self::COMPANY_CODE)->first();
        $createdCompany = false;

        if (!$company) {
            $currencyId = (int) (DB::table('currencies')->orderBy('id')->value('id') ?: 1);
            $result = $setupService->createFromInput((int) $actor->id, [
                'code' => self::COMPANY_CODE,
                'legal_name' => 'Artisan Bakehouse & Cafe Pvt Ltd',
                'trade_name' => 'Artisan Bakehouse & Cafe',
                'industry' => 'cafe_bakery',
                'subtype' => 'cafe_pos',
                'tax_registration_status' => 'unregistered',
                'state_code' => '33',
                'base_currency_id' => $currencyId,
                'timezone' => 'Asia/Kolkata',
                'address' => '42 Espresso Lane, Indiranagar',
                'city' => 'Bengaluru',
                'postal_code' => '560038',
                'phone' => '9845012345',
                'email' => 'cafe@dkenterprises.local',
                'switch_active' => !$this->option('no-switch'),
            ]);
            $company = $result['company'];
            $createdCompany = true;
        }

        $stats = DB::transaction(function () use ($company) {
            $now = now();
            $branchId = (int) DB::table('company_branches')
                ->where('company_id', $company->id)
                ->where('is_active', true)
                ->orderByRaw("CASE WHEN code = 'MAIN' THEN 0 ELSE 1 END")
                ->orderBy('id')
                ->value('id');

            $warehouse = Warehouse::query()
                ->where('company_id', $company->id)
                ->where('is_active', true)
                ->orderBy('id')
                ->first();

            if (!$warehouse && $branchId > 0) {
                $warehouse = Warehouse::createBranchDefault($company->id, $branchId, [
                    'name' => 'Main Cafe Counter',
                    'address' => '42 Espresso Lane, Indiranagar',
                    'phone' => '9845012345',
                    'email' => 'cafe@dkenterprises.local',
                ]);
            }
            $warehouseId = (int) ($warehouse?->id ?? 0);

            // Grant access to all active non-ephemeral local users
            $localUsers = DB::table('users')
                ->where('is_active', true)
                ->where('email', 'not like', '%@erp.local')
                ->get(['id', 'role_id']);

            foreach ($localUsers as $u) {
                DB::table('company_user')->updateOrInsert(
                    ['company_id' => $company->id, 'user_id' => (int) $u->id],
                    [
                        'is_default' => DB::table('company_user')
                            ->where('company_id', $company->id)
                            ->where('user_id', (int) $u->id)
                            ->value('is_default') ?? false,
                        'updated_at' => $now,
                        'created_at' => $now,
                    ]
                );
                if ($branchId > 0) {
                    DB::table('company_user_branches')->updateOrInsert(
                        ['company_id' => $company->id, 'user_id' => (int) $u->id, 'branch_id' => $branchId],
                        []
                    );
                }
            }

            if (!$this->option('no-switch')) {
                $adminIds = $localUsers->where('role_id', 1)->pluck('id')->map(fn ($id) => (int) $id)->all();
                if (!empty($adminIds)) {
                    DB::table('company_user')->whereIn('user_id', $adminIds)->update(['is_default' => false]);
                    DB::table('company_user')
                        ->where('company_id', $company->id)
                        ->whereIn('user_id', $adminIds)
                        ->update(['is_default' => true]);
                }
            }

            // Ensure unit ID exists
            $unitId = (int) (DB::table('units')
                ->where('is_active', true)
                ->orderByRaw("CASE WHEN UPPER(unit_code) = 'PCS' THEN 0 ELSE 1 END")
                ->orderBy('id')
                ->value('id') ?: 1);

            // Ensure default customer group, customers, and biller exist
            $customerGroupId = (int) (DB::table('customer_groups')->orderBy('id')->value('id') ?: 0);
            if ($customerGroupId === 0) {
                $customerGroupId = (int) DB::table('customer_groups')->insertGetId([
                    'name' => 'Cafe Retail',
                    'percentage' => '0',
                    'is_active' => true,
                    'created_at' => $now,
                    'updated_at' => $now,
                ]);
            }

            foreach ([
                ['name' => 'Walk-in Customer', 'phone_number' => '9999999999', 'credit_limit' => 0],
                ['name' => 'Aarav Regulars', 'phone_number' => '9845098450', 'credit_limit' => 5000],
                ['name' => 'Corporate Pantry Co.', 'phone_number' => '9880011223', 'credit_limit' => 25000],
            ] as $cust) {
                $existsCust = DB::table('customers')
                    ->where('company_id', $company->id)
                    ->where('name', $cust['name'])
                    ->exists();
                if (!$existsCust) {
                    DB::table('customers')->insert([
                        'customer_group_id' => $customerGroupId,
                        'name' => $cust['name'],
                        'phone_number' => $cust['phone_number'],
                        'credit_limit' => $cust['credit_limit'],
                        'company_id' => $company->id,
                        'is_active' => true,
                        'created_at' => $now,
                        'updated_at' => $now,
                    ]);
                }
            }

            if (!DB::table('billers')->where('company_id', $company->id)->exists()) {
                DB::table('billers')->insert([
                    'name' => 'Front Counter Cashier',
                    'company_name' => 'Artisan Bakehouse & Cafe',
                    'email' => 'counter@dkenterprises.local',
                    'phone_number' => '9845012345',
                    'address' => '42 Espresso Lane, Indiranagar',
                    'city' => 'Bengaluru',
                    'company_id' => $company->id,
                    'is_active' => true,
                    'created_at' => $now,
                    'updated_at' => $now,
                ]);
            }

            // Ensure 6 categories exist
            $categoryNames = [
                'Hot Coffee & Tea',
                'Cold Brew & Shakes',
                'Fresh Juices & Coolers',
                'Artisan Pastries & Puffs',
                'Sandwiches & Burgers',
                'Cakes & Desserts',
            ];
            $categoryMap = [];
            foreach ($categoryNames as $catName) {
                $catId = DB::table('categories')
                    ->where('company_id', $company->id)
                    ->where('name', $catName)
                    ->value('id');
                if (!$catId) {
                    $catId = DB::table('categories')->insertGetId([
                        'name' => $catName,
                        'is_active' => true,
                        'company_id' => $company->id,
                        'created_at' => $now,
                        'updated_at' => $now,
                    ]);
                }
                $categoryMap[$catName] = (int) $catId;
            }

            $catalog = $this->cafeMenuCatalog();
            $productsSeeded = 0;
            $hasAllowNeg = Schema::hasColumn('products', 'allow_negative_stock');
            $hasProdCompany = Schema::hasColumn('product_warehouse', 'company_id');

            foreach ($catalog as $item) {
                [$code, $name, $catName, $cost, $price, $wholesale, $qty, $featured] = $item;
                $catId = $categoryMap[$catName];

                $product = DB::table('products')
                    ->where('company_id', $company->id)
                    ->where('code', $code)
                    ->first();

                $payload = [
                    'name' => $name,
                    'print_name' => $name,
                    'code' => $code,
                    'type' => 'standard',
                    'barcode_symbology' => 'C128',
                    'category_id' => $catId,
                    'unit_id' => $unitId,
                    'purchase_unit_id' => $unitId,
                    'sale_unit_id' => $unitId,
                    'cost' => $cost,
                    'price' => $price,
                    'wholesale_price' => $wholesale,
                    'qty' => $qty,
                    'alert_quantity' => 10,
                    'featured' => $featured ? 1 : 0,
                    'is_active' => true,
                    'company_id' => $company->id,
                    'updated_at' => $now,
                ];
                if ($hasAllowNeg) {
                    $payload['allow_negative_stock'] = 1;
                }

                if ($product) {
                    $productId = (int) $product->id;
                    DB::table('products')->where('id', $productId)->update($payload);
                } else {
                    $payload['created_at'] = $now;
                    $productId = (int) DB::table('products')->insertGetId($payload);
                }

                if ($warehouseId > 0) {
                    $pwExists = DB::table('product_warehouse')
                        ->where('product_id', $productId)
                        ->where('warehouse_id', $warehouseId)
                        ->exists();
                    $pwData = [
                        'qty' => $qty,
                        'price' => $price,
                        'updated_at' => $now,
                    ];
                    if ($hasProdCompany) {
                        $pwData['company_id'] = $company->id;
                    }
                    if ($pwExists) {
                        DB::table('product_warehouse')
                            ->where('product_id', $productId)
                            ->where('warehouse_id', $warehouseId)
                            ->update($pwData);
                    } else {
                        $pwData['product_id'] = $productId;
                        $pwData['warehouse_id'] = $warehouseId;
                        $pwData['created_at'] = $now;
                        DB::table('product_warehouse')->insert($pwData);
                    }
                }
                $productsSeeded++;
            }

            return [
                'warehouse_id' => $warehouseId,
                'categories' => count($categoryMap),
                'products' => $productsSeeded,
            ];
        });

        $statusLabel = $createdCompany ? 'Created' : 'Updated';
        $this->info("{$statusLabel} local Cafe company [{$company->id}] {$company->trade_name} ({$company->code})");
        $this->info("Categories: {$stats['categories']}, Products: {$stats['products']}, Warehouse ID: {$stats['warehouse_id']}");

        return self::SUCCESS;
    }

    /**
     * 50 distinct cafe & bakery products across 6 categories.
     * Format: [sku_code, name, category_name, cost, price, wholesale_price, qty, featured]
     */
    private function cafeMenuCatalog(): array
    {
        return [
            // Hot Coffee & Tea (10)
            ['CAF-001', 'Single Espresso Shot', 'Hot Coffee & Tea', 28, 90, 75, 120, true],
            ['CAF-002', 'Classic Filter Coffee', 'Hot Coffee & Tea', 20, 60, 50, 180, true],
            ['CAF-003', 'Artisan Cappuccino', 'Hot Coffee & Tea', 42, 140, 120, 140, true],
            ['CAF-004', 'Velvet Cafe Latte', 'Hot Coffee & Tea', 45, 150, 130, 135, true],
            ['CAF-005', 'Belgian Hot Mocha', 'Hot Coffee & Tea', 55, 170, 145, 95, false],
            ['CAF-006', 'Caramel Flat White', 'Hot Coffee & Tea', 48, 160, 135, 90, false],
            ['CAF-007', 'Cardamom Masala Chai', 'Hot Coffee & Tea', 15, 45, 38, 220, true],
            ['CAF-008', 'Ginger Honey Lemon Tea', 'Hot Coffee & Tea', 18, 55, 45, 160, false],
            ['CAF-009', 'Matcha Green Latte', 'Hot Coffee & Tea', 62, 185, 160, 65, false],
            ['CAF-010', 'Hibiscus Cinnamon Infusion', 'Hot Coffee & Tea', 22, 75, 62, 110, false],

            // Cold Brew & Shakes (9)
            ['CAF-011', 'Signature Iced Cold Brew', 'Cold Brew & Shakes', 48, 165, 140, 110, true],
            ['CAF-012', 'Vietnamese Iced Coffee', 'Cold Brew & Shakes', 52, 175, 150, 95, false],
            ['CAF-013', 'Hazelnut Frappe Freeze', 'Cold Brew & Shakes', 60, 195, 170, 85, true],
            ['CAF-014', 'Belgian Choco Milkshake', 'Cold Brew & Shakes', 58, 180, 155, 90, false],
            ['CAF-015', 'Salted Caramel Shake', 'Cold Brew & Shakes', 56, 175, 150, 80, false],
            ['CAF-016', 'Oreo Crunch Thick Shake', 'Cold Brew & Shakes', 62, 190, 165, 75, false],
            ['CAF-017', 'Espresso Tonic Cooler', 'Cold Brew & Shakes', 50, 160, 135, 85, false],
            ['CAF-018', 'Classic Peach Iced Tea', 'Cold Brew & Shakes', 26, 95, 80, 140, false],
            ['CAF-019', 'Biscoff Cream Latte Iced', 'Cold Brew & Shakes', 68, 210, 180, 60, false],

            // Fresh Juices & Coolers (7)
            ['CAF-020', 'Fresh Valencia Orange Juice', 'Fresh Juices & Coolers', 42, 130, 110, 90, true],
            ['CAF-021', 'Watermelon Mint Cooler', 'Fresh Juices & Coolers', 28, 95, 80, 120, false],
            ['CAF-022', 'Ruby Pomegranate Juice', 'Fresh Juices & Coolers', 55, 155, 130, 75, false],
            ['CAF-023', 'Virgin Cucumber Mojito', 'Fresh Juices & Coolers', 30, 110, 95, 130, false],
            ['CAF-024', 'Pineapple Basil Fizz', 'Fresh Juices & Coolers', 32, 115, 98, 100, false],
            ['CAF-025', 'Cold Pressed ABC Detox', 'Fresh Juices & Coolers', 48, 145, 125, 70, false],
            ['CAF-026', 'Sparkling Kokum Soda', 'Fresh Juices & Coolers', 22, 85, 70, 140, false],

            // Artisan Pastries & Puffs (9)
            ['CAF-027', 'French Butter Croissant', 'Artisan Pastries & Puffs', 44, 120, 100, 80, true],
            ['CAF-028', 'Pain au Chocolat', 'Artisan Pastries & Puffs', 52, 145, 120, 65, false],
            ['CAF-029', 'Masala Veg Puff', 'Artisan Pastries & Puffs', 18, 45, 38, 160, true],
            ['CAF-030', 'Pepper Egg Puff', 'Artisan Pastries & Puffs', 24, 55, 46, 150, false],
            ['CAF-031', 'Garlic Herb Paneer Puff', 'Artisan Pastries & Puffs', 28, 65, 55, 120, false],
            ['CAF-032', 'Roasted Chicken Puff', 'Artisan Pastries & Puffs', 34, 80, 68, 110, false],
            ['CAF-033', 'Classic Cinnamon Roll', 'Artisan Pastries & Puffs', 45, 130, 110, 70, false],
            ['CAF-034', 'Sourdough Garlic Knot (2 pcs)', 'Artisan Pastries & Puffs', 38, 110, 92, 90, false],
            ['CAF-035', 'Jam & Whipped Cream Bun', 'Artisan Pastries & Puffs', 20, 55, 45, 140, false],

            // Sandwiches & Burgers (8)
            ['CAF-036', 'Pesto Mozzarella Panini', 'Sandwiches & Burgers', 72, 195, 165, 65, true],
            ['CAF-037', 'Smoky Paneer Tikka Sandwich', 'Sandwiches & Burgers', 68, 185, 155, 75, false],
            ['CAF-038', 'Classic Veg Club Triple Decker', 'Sandwiches & Burgers', 64, 175, 150, 80, false],
            ['CAF-039', 'Peri Peri Chicken Baguette', 'Sandwiches & Burgers', 85, 225, 190, 60, false],
            ['CAF-040', 'Crispy Herb Veg Burger', 'Sandwiches & Burgers', 58, 160, 135, 85, false],
            ['CAF-041', 'Truffle Mushroom Melt Toast', 'Sandwiches & Burgers', 78, 210, 180, 50, false],
            ['CAF-042', 'Avocado Sourdough Tartine', 'Sandwiches & Burgers', 90, 240, 205, 45, false],
            ['CAF-043', 'Spinach & Corn Quesadilla', 'Sandwiches & Burgers', 62, 170, 145, 70, false],

            // Cakes & Desserts (7)
            ['CAF-044', 'Dark Fudge Walnut Brownie', 'Cakes & Desserts', 40, 115, 95, 100, true],
            ['CAF-045', 'New York Baked Cheesecake', 'Cakes & Desserts', 85, 220, 185, 45, false],
            ['CAF-046', 'Classic Espresso Tiramisu Cup', 'Cakes & Desserts', 82, 215, 180, 50, false],
            ['CAF-047', 'Blueberry Crumble Muffin', 'Cakes & Desserts', 38, 105, 88, 90, false],
            ['CAF-048', 'Choco Chip Chunk Cookie', 'Cakes & Desserts', 26, 75, 62, 130, false],
            ['CAF-049', 'Red Velvet Cream Cheese Slice', 'Cakes & Desserts', 74, 195, 165, 55, false],
            ['CAF-050', 'Warm Banana Walnut Loaf Slice', 'Cakes & Desserts', 35, 95, 80, 95, false],
        ];
    }
}
