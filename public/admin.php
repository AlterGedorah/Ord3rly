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
$authUser = require_role('admin');
$admin = make_admin($pdo, $authUser);

$message = null;
$flash = $_SESSION['admin_flash'] ?? [];
unset($_SESSION['admin_flash']);

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    $action = (string) ($_POST['action'] ?? '');
    $result = [];

    try {
        if ($action === 'add_category') {
            $catName = trim((string) ($_POST['category_name'] ?? ''));
            $admin->manageCategories($catName);
            $result['message'] = 'Category added.';
        } elseif ($action === 'update_category') {
            $categoryId = (int) ($_POST['category_id'] ?? 0);
            $catName = trim((string) ($_POST['category_name'] ?? ''));
            if ($categoryId <= 0) {
                throw new \InvalidArgumentException('Unknown category.');
            }
            $admin->manageCategories($catName, $categoryId);
            $result['message'] = 'Category renamed.';
        } elseif ($action === 'delete_category') {
            $categoryId = (int) ($_POST['category_id'] ?? 0);
            if ($categoryId <= 0) {
                throw new \InvalidArgumentException('Unknown category.');
            }
            $admin->deleteCategory($categoryId);
            $result['message'] = 'Category and its menu items deleted.';
        } elseif ($action === 'add_item') {
            $categoryId = (int) ($_POST['category_id'] ?? 0);
            $itemName = trim((string) ($_POST['item_name'] ?? ''));
            $price = (float) ($_POST['price'] ?? 0);
            $isMto = isset($_POST['is_made_to_order']);
            $admin->manageMenu($categoryId, $itemName, $price, $isMto);
            $result['message'] = 'Menu item added.';
        } elseif ($action === 'update_item') {
            $itemId = (int) ($_POST['item_id'] ?? 0);
            $categoryId = (int) ($_POST['category_id'] ?? 0);
            $itemName = trim((string) ($_POST['item_name'] ?? ''));
            $price = (float) ($_POST['price'] ?? 0);
            if ($itemId <= 0) {
                throw new \InvalidArgumentException('Unknown menu item.');
            }
            if ($itemName === '' || mb_strlen($itemName) > 60) {
                throw new \InvalidArgumentException('Item name is required (60 characters max).');
            }
            if ($price <= 0) {
                throw new \InvalidArgumentException('Price must be above 0.');
            }
            $admin->updateMenuItem(
                $itemId,
                $categoryId,
                $itemName,
                $price,
                isset($_POST['is_available']),
                isset($_POST['is_made_to_order'])
            );
            $result['message'] = 'Menu item updated.';
        } elseif ($action === 'toggle_item') {
            // one-tap availability switch: re-save the item with only is_available flipped
            $itemId = (int) ($_POST['item_id'] ?? 0);
            $row = null;
            foreach ($pdo->query('SELECT * FROM public.fn_menu(NULL, false)')->fetchAll(PDO::FETCH_ASSOC) as $r) {
                if ((int) $r['item_id'] === $itemId) {
                    $row = $r;
                    break;
                }
            }
            if ($row === null) {
                throw new \InvalidArgumentException('Unknown menu item.');
            }
            $nowAvailable = !($row['is_available'] === true || $row['is_available'] === 't' || $row['is_available'] === 1 || $row['is_available'] === '1');
            $isMto = $row['is_made_to_order'] === true || $row['is_made_to_order'] === 't' || $row['is_made_to_order'] === 1 || $row['is_made_to_order'] === '1';
            $admin->updateMenuItem(
                $itemId,
                (int) $row['category_id'],
                (string) $row['name'],
                (float) $row['price'],
                $nowAvailable,
                $isMto
            );
            $result['message'] = '"' . $row['name'] . '" is now ' . ($nowAvailable ? 'available.' : 'unavailable.');
        } elseif ($action === 'delete_item') {
            $itemId = (int) ($_POST['item_id'] ?? 0);
            if ($itemId <= 0) {
                throw new \InvalidArgumentException('Unknown menu item.');
            }
            $admin->deleteMenuItem($itemId);
            $result['message'] = 'Menu item removed.';
        } elseif ($action === 'backup_db') {
            $script = '/data/data/com.termux/files/home/Ord3rly/backup.sh';
            // shortcut: synchronous CLI call; move to a background job if DB dumps get large
            $cmd = '/data/data/com.termux/files/usr/bin/bash ' . escapeshellarg($script) . ' backup 2>&1';
            $output = [];
            $exitCode = 0;
            exec($cmd, $output, $exitCode);

            if ($exitCode !== 0) {
                throw new \RuntimeException(implode("\n", $output) ?: 'Backup failed.');
            }
            $result['message'] = 'Backup saved: ' . basename(trim((string) end($output)));
        } elseif ($action === 'restore_db') {
            $file = basename((string) ($_POST['backup_file'] ?? ''));
            if ($file === '') {
                throw new \InvalidArgumentException('Missing backup file.');
            }
            $script = '/data/data/com.termux/files/home/Ord3rly/backup.sh';
            // shortcut: synchronous restore; run manually via CLI if database size grows
            $cmd = '/data/data/com.termux/files/usr/bin/bash ' . escapeshellarg($script) . ' restore ' . escapeshellarg($file) . ' 2>&1';
            $output = [];
            $exitCode = 0;
            exec($cmd, $output, $exitCode);

            if ($exitCode !== 0) {
                throw new \RuntimeException(implode("\n", $output) ?: 'Restore failed.');
            }
            $result['message'] = 'Restored backup: ' . $file;
        } else {
            throw new \InvalidArgumentException('Unknown action.');
        }
    } catch (\Throwable $e) {
        $result['error'] = friendly_error($e);
    }

    $_SESSION['admin_flash'] = $result;
    header('Location: admin.php');
    exit;
}

$message = $flash['message'] ?? null;
$error = $flash['error'] ?? null;
$truthy = static fn(mixed $v): bool => $v === true || $v === 't' || $v === 1 || $v === '1';
$categories = $pdo->query('SELECT category_id, name FROM public.categories WHERE NOT is_deleted ORDER BY name')->fetchAll(PDO::FETCH_ASSOC);
$menuItems = $pdo->query('SELECT * FROM public.fn_menu(NULL, false)')->fetchAll(PDO::FETCH_ASSOC);
$itemCounts = [];
foreach ($menuItems as $row) {
    $itemCounts[(int) $row['category_id']] = ($itemCounts[(int) $row['category_id']] ?? 0) + 1;
}
$backupDir = '/data/data/com.termux/files/home/ord3rly_backups';
$backupFiles = is_dir($backupDir) ? glob($backupDir . '/*.sql') : [];
rsort($backupFiles);
?>
<?php
$pageTitle = 'Ord3rly — Menu & Admin';
$active = 'admin';
require __DIR__ . '/partials/header.php';
?>

<div class="page">
    <div>
        <h1>Menu &amp; Admin</h1>
        <p>Add, edit, hide or remove menu items and categories.</p>
    </div>

    <?php if ($message !== null): ?>
        <div class="alert alert-success"><?= htmlspecialchars($message, ENT_QUOTES, 'UTF-8') ?></div>
    <?php endif; ?>
    <?php if ($error !== null): ?>
        <div class="alert alert-danger"><?= htmlspecialchars($error, ENT_QUOTES, 'UTF-8') ?></div>
    <?php endif; ?>

    <div class="row g-3 mb-3">
        <div class="col-lg-6">
            <div class="card set-card h-100">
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
        <div class="col-lg-6">
            <div class="card set-card h-100">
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
            </div>
        </div>
    </div>

    <div class="card set-card table-responsive mb-3">
        <h3>Categories</h3>
        <table class="table mb-0">
            <thead>
                <tr>
                    <th>Name</th>
                    <th>Items</th>
                    <th style="min-width:260px"></th>
                </tr>
            </thead>
            <tbody>
                <?php foreach ($categories as $cat): ?>
                    <?php $cid = (int) $cat['category_id']; ?>
                    <tr>
                        <td><?= e((string) $cat['name']) ?></td>
                        <td><?= (int) ($itemCounts[$cid] ?? 0) ?></td>
                        <td>
                            <details class="staff-edit">
                                <summary><i class="fa-solid fa-pen-to-square me-1"></i>Edit</summary>
                                <form method="post" class="mb-2">
                                    <?= csrf_field() ?>
                                    <input type="hidden" name="action" value="update_category">
                                    <input type="hidden" name="category_id" value="<?= $cid ?>">
                                    <label class="form-label d-block">Category name
                                        <input class="form-control" type="text" name="category_name" maxlength="40"
                                            value="<?= e((string) $cat['name']) ?>" required>
                                    </label>
                                    <button class="btn btn-primary btn-sm" type="submit">Save changes</button>
                                </form>
                                <form method="post" onsubmit="return confirm('Delete this category and ALL of its menu items? This cannot be undone.');">
                                    <?= csrf_field() ?>
                                    <input type="hidden" name="action" value="delete_category">
                                    <input type="hidden" name="category_id" value="<?= $cid ?>">
                                    <button class="btn btn-light btn-sm" type="submit"><i
                                            class="fa-solid fa-trash me-1"></i>Delete category</button>
                                </form>
                            </details>
                        </td>
                    </tr>
                <?php endforeach; ?>
                <?php if (!$categories): ?>
                    <tr>
                        <td colspan="3" class="text-muted">No categories yet.</td>
                    </tr>
                <?php endif; ?>
            </tbody>
        </table>
    </div>

    <div class="card set-card table-responsive">
        <h3>All Menu Items</h3>
        <input id="itemSearch" type="search" class="form-control mb-3" placeholder="Search menu items by name or category…" autocomplete="off" aria-label="Search menu items">
        <table class="table table-hover mb-0">
            <thead>
                <tr>
                    <th>Item</th>
                    <th>Category</th>
                    <th>Price</th>
                    <th>MTO</th>
                    <th>Available</th>
                    <th style="min-width:260px"></th>
                </tr>
            </thead>
            <tbody>
                <?php foreach ($menuItems as $row): ?>
                    <?php
                    $iid = (int) $row['item_id'];
                    $isAvail = $truthy($row['is_available']);
                    $isMtoRow = $truthy($row['is_made_to_order']);
                    ?>
                    <tr class="item-row" data-search="<?= e(mb_strtolower($row['name'] . ' ' . $row['category'])) ?>">
                        <td><?= e((string) $row['name']) ?></td>
                        <td><?= e((string) $row['category']) ?></td>
                        <td><?= peso($row['price']) ?></td>
                        <td><?= $isMtoRow ? 'Yes' : 'No' ?></td>
                        <td>
                            <form method="post" class="d-inline">
                                <?= csrf_field() ?>
                                <input type="hidden" name="action" value="toggle_item">
                                <input type="hidden" name="item_id" value="<?= $iid ?>">
                                <button class="chip <?= $isAvail ? 'chip-ok' : 'chip-bad' ?>" type="submit"
                                    style="border:0;cursor:pointer" title="Click to switch">
                                    <?= $isAvail ? 'Available' : 'Unavailable' ?>
                                </button>
                            </form>
                        </td>
                        <td>
                            <details class="staff-edit">
                                <summary><i class="fa-solid fa-pen-to-square me-1"></i>Edit</summary>
                                <form method="post" class="mb-2">
                                    <?= csrf_field() ?>
                                    <input type="hidden" name="action" value="update_item">
                                    <input type="hidden" name="item_id" value="<?= $iid ?>">
                                    <label class="form-label d-block">Category
                                        <select class="form-select" name="category_id" required>
                                            <?php foreach ($categories as $cat): ?>
                                                <option value="<?= (int) $cat['category_id'] ?>" <?= (int) $cat['category_id'] === (int) $row['category_id'] ? 'selected' : '' ?>>
                                                    <?= e((string) $cat['name']) ?>
                                                </option>
                                            <?php endforeach; ?>
                                        </select>
                                    </label>
                                    <label class="form-label d-block">Item name
                                        <input class="form-control" type="text" name="item_name" maxlength="60"
                                            value="<?= e((string) $row['name']) ?>" required>
                                    </label>
                                    <label class="form-label d-block">Price (₱)
                                        <input class="form-control" type="number" name="price" step="0.01" min="0.01"
                                            value="<?= e(number_format((float) $row['price'], 2, '.', '')) ?>" required>
                                    </label>
                                    <label class="d-flex align-items-center gap-2 mb-1">
                                        <input class="form-check-input mt-0" type="checkbox" name="is_made_to_order"
                                            value="1" <?= $isMtoRow ? 'checked' : '' ?>>
                                        Made-to-Order item
                                    </label>
                                    <label class="d-flex align-items-center gap-2 mb-2">
                                        <input class="form-check-input mt-0" type="checkbox" name="is_available" value="1"
                                            <?= $isAvail ? 'checked' : '' ?>>
                                        Available on the POS
                                    </label>
                                    <button class="btn btn-primary btn-sm" type="submit">Save changes</button>
                                </form>
                                <form method="post" onsubmit="return confirm('Remove this item from the menu?');">
                                    <?= csrf_field() ?>
                                    <input type="hidden" name="action" value="delete_item">
                                    <input type="hidden" name="item_id" value="<?= $iid ?>">
                                    <button class="btn btn-light btn-sm" type="submit"><i
                                            class="fa-solid fa-trash me-1"></i>Remove item</button>
                                </form>
                            </details>
                        </td>
                    </tr>
                <?php endforeach; ?>
                <?php if (!$menuItems): ?>
                    <tr>
                        <td colspan="6" class="text-muted">No menu items yet.</td>
                    </tr>
                <?php endif; ?> <tr id="noMatch" hidden>
                    <td colspan="6" class="text-muted">No menu items match your search.</td>
                </tr>
            </tbody>
        </table>
    </div>
    
    <div class="card set-card my-4">
        <h3>Database Backups</h3>
        <p class="text-muted small mb-3">
            Create, list, or restore on-demand PostgreSQL <code>.sql</code> backups.
        </p>

        <form method="post" class="mb-3">
            <?= csrf_field() ?>
            <button type="submit" name="action" value="backup_db" class="btn btn-primary btn-sm">Run Backup</button>
        </form>

        <?php if ($backupFiles): ?>
            <table class="table table-sm mb-0">
                <tbody>
                        <?php foreach ($backupFiles as $path):
                            $fname = basename($path); ?>
                        <tr>
                            <td><code><?= e($fname) ?></code></td>
                            <td class="text-end">
                                <form method="post" class="d-inline"
                                    onsubmit="return confirm('Restore <?= e($fname) ?>? This overwrites current DB data.');">
                                            <?= csrf_field() ?>
                                    <input type="hidden" name="action" value="restore_db">
                                    <input type="hidden" name="backup_file" value="<?= e($fname) ?>">
                                    <button type="submit" class="btn btn-outline-danger btn-sm">Restore</button>
                                </form>
                            </td>
                        </tr>
                        <?php endforeach; ?>
                </tbody>
            </table>
        <?php else: ?>
            <p class="text-muted small mb-0">No backup files found.</p>
        <?php endif; ?>
    </div>
</div>

<script>
    (() => {
        const box = document.getElementById('itemSearch');
        if (!box) return;
        const rows = document.querySelectorAll('.item-row');
        const none = document.getElementById('noMatch');
        box.addEventListener('input', () => {
            const q = box.value.trim().toLowerCase();
            let shown = 0;
            rows.forEach((r) => {
                const hit = r.dataset.search.includes(q);
                r.hidden = !hit;
                if (hit) shown++;
            });
            none.hidden = shown !== 0 || rows.length === 0;
        });
    })();
</script>

<?php require __DIR__ . '/partials/footer.php'; ?>