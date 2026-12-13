<?php
declare(strict_types=1);

require_once __DIR__ . '/../config/db_conn.php';
require_once __DIR__ . '/../config/auth.php';
require_once __DIR__ . '/../models/User.php';
require_once __DIR__ . '/../models/Cashier.php';
require_once __DIR__ . '/../models/Admin.php';
require_once __DIR__ . '/../models/Category.php';
require_once __DIR__ . '/../models/MenuItem.php';

use Ord3rly\Models\Admin;

/** @var PDO $pdo */
$authUser = require_role('admin');          // cashiers get a 403, signed-out visitors go to login.php
$admin = make_admin($pdo, $authUser);

$message = null;
$error = null;

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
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
        $error = friendly_error($e);
    }
}

$categories = $pdo->query('SELECT category_id, name FROM public.categories ORDER BY name')->fetchAll(PDO::FETCH_ASSOC);
$menuItems = $pdo->query('SELECT * FROM public.fn_menu(NULL, false)')->fetchAll(PDO::FETCH_ASSOC);
?>
<?php
$pageTitle = 'Ord3rly — Menu & Admin';
$active = 'admin';
require __DIR__ . '/partials/header.php';
?>

<div class="page">
    <div class="page-head">
        <h1>Menu &amp; Admin</h1>
    </div>

    <?php if ($message !== null): ?>
        <div class="alert alert-success"><?= htmlspecialchars($message, ENT_QUOTES, 'UTF-8') ?></div>
    <?php endif; ?>
    <?php if ($error !== null): ?>
        <div class="alert alert-danger"><?= htmlspecialchars($error, ENT_QUOTES, 'UTF-8') ?></div>
    <?php endif; ?>

    <div class="row g-3 mb-3">
        <div class="col-lg-6"><div class="card set-card h-100">
            <h3>Add Category</h3>
            <form method="post">
                <?= csrf_field() ?>
                <input type="hidden" name="action" value="add_category">
                <label class="form-label d-block">Category Name
                    <input class="form-control" type="text" name="category_name" maxlength="40" required>
                </label>
                <button class="btn btn-primary" type="submit">Save Category</button>
            </form>
        </div>

        </div>
        <div class="col-lg-6"><div class="card set-card h-100">
            <h3>Add Menu Item</h3>
            <form method="post">
                <?= csrf_field() ?>
                <input type="hidden" name="action" value="add_item">
                <label class="form-label d-block">Category
                    <select class="form-select" name="category_id" required>
                        <option value="">-- Select Category --</option>
                        <?php foreach ($categories as $cat): ?>
                            <option value="<?= (int) $cat['category_id'] ?>">
                                <?= htmlspecialchars((string) $cat['name'], ENT_QUOTES, 'UTF-8') ?>
                            </option>
                        <?php endforeach; ?>
                    </select>
                </label>
                <label class="form-label d-block">Item Name
                    <input class="form-control" type="text" name="item_name" maxlength="60" required>
                </label>
                <label class="form-label d-block">Price (₱)
                    <input class="form-control" type="number" name="price" step="0.01" min="0.01" required>
                </label>
                <label style="display:flex; align-items:center; gap:8px; margin-top:10px;">
                    <input type="checkbox" name="is_made_to_order" value="1" class="form-check-input mt-0">
                    Made-to-Order item
                </label>
                <button class="btn btn-primary" type="submit">Save Menu Item</button>
            </form>
        </div></div>
    </div>

    <div class="card set-card table-responsive">
        <h3>All Menu Items</h3>
        <table class="table table-hover mb-0">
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
</div>

<?php require __DIR__ . '/partials/footer.php'; ?>
