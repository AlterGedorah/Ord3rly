<?php
declare(strict_types=1);

require_once __DIR__ . '/../config/db_conn.php';
require_once __DIR__ . '/../models/User.php';
require_once __DIR__ . '/../models/Cashier.php';
require_once __DIR__ . '/../models/Admin.php';
require_once __DIR__ . '/../models/Category.php';
require_once __DIR__ . '/../models/MenuItem.php';

use Ord3rly\Models\Admin;

/** @var PDO $pdo */
$adminId = 1; // Set to your admin user_id from public.users
$admin = new Admin($pdo, userId: $adminId, username: 'admin', isActive: true, fullName: 'System Admin', role: 'admin');

$message = null;
$error = null;

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    $action = $_POST['action'] ?? '';

    try {
        if ($action === 'add_category') {
            $catName = trim((string) ($_POST['category_name'] ?? ''));
            $admin->manageCategories($catName);
            $message = 'Category added.';
        } elseif ($action === 'add_item') {
            $categoryId = (int) ($_POST['category_id'] ?? 0);
            $itemName = trim((string) ($_POST['item_name'] ?? ''));
            $price = (float) ($_POST['price'] ?? 0);
            $isMto = isset($_POST['is_made_to_order']);
            $admin->manageMenu($categoryId, $itemName, $price, $isMto);
            $message = 'Menu item added.';
        }
    } catch (\Throwable $e) {
        $error = $e->getMessage();
    }
}

$categories = $pdo->query('SELECT category_id, name FROM public.categories ORDER BY name')->fetchAll(PDO::FETCH_ASSOC);
$menuItems = $pdo->query('SELECT * FROM public.fn_menu(NULL, false)')->fetchAll(PDO::FETCH_ASSOC);
?>
<!DOCTYPE html>
<html lang="en">

<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Ord3rly Admin — Menu &amp; Categories</title>
    <style>
        * {
            box-sizing: border-box;
            font-family: system-ui, -apple-system, sans-serif;
        }

        body {
            margin: 0;
            padding: 14px;
            background: #f4f5f7;
            color: #1a1a1a;
        }

        .grid {
            display: grid;
            grid-template-columns: 1fr 1fr;
            gap: 12px;
        }

        @media (max-width: 820px) {
            .grid {
                grid-template-columns: 1fr;
            }
        }

        .card {
            background: #fff;
            border: 1px solid #ddd;
            border-radius: 8px;
            padding: 14px;
            margin-bottom: 12px;
        }

        label {
            display: block;
            margin-top: 8px;
        }

        input,
        select {
            width: 100%;
            min-height: 44px;
            padding: 8px;
            margin-top: 4px;
            border: 1px solid #bbb;
            border-radius: 6px;
            font-size: 15px;
        }

        button {
            min-height: 48px;
            padding: 10px 16px;
            margin-top: 12px;
            border: 1px solid #111;
            border-radius: 6px;
            background: #111;
            color: #fff;
            font-size: 15px;
            cursor: pointer;
        }

        .ok {
            background: #e6f7ed;
            border: 1px solid #1b7a43;
            color: #12542e;
            padding: 10px;
            border-radius: 6px;
            margin-bottom: 12px;
        }

        .err {
            background: #ffe5e5;
            border: 1px solid #c00;
            color: #900;
            padding: 10px;
            border-radius: 6px;
            margin-bottom: 12px;
        }

        table {
            width: 100%;
            border-collapse: collapse;
        }

        th,
        td {
            text-align: left;
            padding: 8px;
            border-bottom: 1px solid #eee;
        }
    </style>
</head>

<body>
    <h2>Ord3rly Admin — Categories &amp; Menu Items</h2>
    <p><a href="index.php">Back to Cashier POS</a></p>

    <?php if ($message !== null): ?>
        <div class="ok"><?= htmlspecialchars($message, ENT_QUOTES, 'UTF-8') ?></div>
    <?php endif; ?>
    <?php if ($error !== null): ?>
        <div class="err"><?= htmlspecialchars($error, ENT_QUOTES, 'UTF-8') ?></div>
    <?php endif; ?>

    <div class="grid">
        <div class="card">
            <h3>Add Category</h3>
            <form method="post">
                <input type="hidden" name="action" value="add_category">
                <label>Category Name
                    <input type="text" name="category_name" maxlength="40" required>
                </label>
                <button type="submit">Save Category</button>
            </form>
        </div>

        <div class="card">
            <h3>Add Menu Item</h3>
            <form method="post">
                <input type="hidden" name="action" value="add_item">
                <label>Category
                    <select name="category_id" required>
                        <option value="">-- Select Category --</option>
                        <?php foreach ($categories as $cat): ?>
                            <option value="<?= (int) $cat['category_id'] ?>">
                                <?= htmlspecialchars((string) $cat['name'], ENT_QUOTES, 'UTF-8') ?>
                            </option>
                        <?php endforeach; ?>
                    </select>
                </label>
                <label>Item Name
                    <input type="text" name="item_name" maxlength="60" required>
                </label>
                <label>Price (₱)
                    <input type="number" name="price" step="0.01" min="0.01" required>
                </label>
                <label style="display:flex; align-items:center; gap:8px; margin-top:10px;">
                    <input type="checkbox" name="is_made_to_order" value="1" style="width:auto; min-height:auto;">
                    Made-to-Order item
                </label>
                <button type="submit">Save Menu Item</button>
            </form>
        </div>
    </div>

    <div class="card">
        <h3>All Menu Items</h3>
        <table>
            <thead>
                <tr>
                    <th>Item</th>
                    <th>Category</th>
                    <th>Price</th>
                    <th>MTO</th>
                    <th>Available</th>
                </tr>
            </thead>
            <tbody>
                <?php foreach ($menuItems as $row): ?>
                    <tr>
                        <td><?= htmlspecialchars((string) $row['name'], ENT_QUOTES, 'UTF-8') ?></td>
                        <td><?= htmlspecialchars((string) $row['category'], ENT_QUOTES, 'UTF-8') ?></td>
                        <td>₱<?= number_format((float) $row['price'], 2) ?></td>
                        <td><?= !empty($row['is_made_to_order']) ? 'Yes' : 'No' ?></td>
                        <td><?= !empty($row['is_available']) ? 'Yes' : 'No' ?></td>
                    </tr>
                <?php endforeach; ?>
            </tbody>
        </table>
    </div>
</body>

</html>