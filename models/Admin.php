<?php

declare(strict_types=1);

namespace Ord3rly\Models;

use PDO;

final class Admin extends User
{
    public function manageMenu(
        int $categoryId,
        string $name,
        float $price,
        bool $isMadeToOrder = false,
        ?int $itemId = null,
        bool $isAvailable = true
    ): void {
        $this->pdo->query('BEGIN');
        try {
            if ($itemId === null) {
                $stmt = $this->pdo->prepare(
                    'CALL public.sp_create_menu_item(:user_id, :category_id, :name, :price, :mto, :item_id)'
                );
                $outId = null;
                $stmt->bindValue(':user_id', $this->getUserId(), PDO::PARAM_INT);
                $stmt->bindValue(':category_id', $categoryId, PDO::PARAM_INT);
                $stmt->bindValue(':name', $name, PDO::PARAM_STR);
                $stmt->bindValue(':price', $price, PDO::PARAM_STR);
                $stmt->bindValue(':mto', $isMadeToOrder, PDO::PARAM_BOOL);
                $stmt->bindParam(':item_id', $outId, PDO::PARAM_INT | PDO::PARAM_INPUT_OUTPUT, 12);
                $stmt->execute();
            } else {
                $this->callUpdateMenuItem($itemId, $categoryId, $name, $price, $isAvailable, $isMadeToOrder);
            }
            $this->pdo->query('COMMIT');
        } catch (\Throwable $e) {
            $this->pdo->query('ROLLBACK');
            throw $e;
        }
    }
    /** Edit an existing menu item (name, price, category, availability, made-to-order). */
    public function updateMenuItem(
        int $itemId,
        int $categoryId,
        string $name,
        float $price,
        bool $isAvailable,
        bool $isMadeToOrder
    ): void {
        $this->pdo->query('BEGIN');
        try {
            $this->callUpdateMenuItem($itemId, $categoryId, $name, $price, $isAvailable, $isMadeToOrder);
            $this->pdo->query('COMMIT');
        } catch (\Throwable $e) {
            $this->pdo->query('ROLLBACK');
            throw $e;
        }
    }

    /** Remove a menu item. Items that already appear on past orders are soft-deleted by the database. */
    public function deleteMenuItem(int $itemId): void
    {
        $this->pdo->query('BEGIN');
        try {
            $stmt = $this->pdo->prepare('CALL public.sp_delete_menu_item(:user_id, :item_id)');
            $stmt->bindValue(':user_id', $this->getUserId(), PDO::PARAM_INT);
            $stmt->bindValue(':item_id', $itemId, PDO::PARAM_INT);
            $stmt->execute();
            $this->pdo->query('COMMIT');
        } catch (\Throwable $e) {
            $this->pdo->query('ROLLBACK');
            throw $e;
        }
    }

    /** Delete a category (the database refuses while it still has menu items). */
    public function deleteCategory(int $categoryId): void
    {
        $this->pdo->query('BEGIN');
        try {
            $stmt = $this->pdo->prepare('CALL public.sp_delete_category(:user_id, :category_id)');
            $stmt->bindValue(':user_id', $this->getUserId(), PDO::PARAM_INT);
            $stmt->bindValue(':category_id', $categoryId, PDO::PARAM_INT);
            $stmt->execute();
            $this->pdo->query('COMMIT');
        } catch (\Throwable $e) {
            $this->pdo->query('ROLLBACK');
            throw $e;
        }
    }

    /** Runs sp_update_menu_item; caller owns the transaction. Booleans are bound explicitly (PDO sends false as '' otherwise). */
    private function callUpdateMenuItem(
        int $itemId,
        int $categoryId,
        string $name,
        float $price,
        bool $isAvailable,
        bool $isMadeToOrder
    ): void {
        $stmt = $this->pdo->prepare(
            'CALL public.sp_update_menu_item(:user_id, :item_id, :category_id, :name, :price, :available, :mto)'
        );
        $stmt->bindValue(':user_id', $this->getUserId(), PDO::PARAM_INT);
        $stmt->bindValue(':item_id', $itemId, PDO::PARAM_INT);
        $stmt->bindValue(':category_id', $categoryId, PDO::PARAM_INT);
        $stmt->bindValue(':name', $name, PDO::PARAM_STR);
        $stmt->bindValue(':price', $price, PDO::PARAM_STR);
        $stmt->bindValue(':available', $isAvailable, PDO::PARAM_BOOL);
        $stmt->bindValue(':mto', $isMadeToOrder, PDO::PARAM_BOOL);
        $stmt->execute();
    }
    public function manageCategories(string $name, ?int $categoryId = null): void
    {
        $this->pdo->query('BEGIN');
        try {
            if ($categoryId === null) {
                $stmt = $this->pdo->prepare('CALL public.sp_create_category(:user_id, :name, :category_id)');
                $outId = null;
                $stmt->bindValue(':user_id', $this->getUserId(), PDO::PARAM_INT);
                $stmt->bindValue(':name', $name, PDO::PARAM_STR);
                $stmt->bindParam(':category_id', $outId, PDO::PARAM_INT | PDO::PARAM_INPUT_OUTPUT, 12);
                $stmt->execute();
            } else {
                $stmt = $this->pdo->prepare('CALL public.sp_update_category(:user_id, :category_id, :name)');
                $stmt->execute([
                    ':user_id' => $this->getUserId(),
                    ':category_id' => $categoryId,
                    ':name' => $name,
                ]);
            }
            $this->pdo->query('COMMIT');
        } catch (\Throwable $e) {
            $this->pdo->query('ROLLBACK');
            throw $e;
        }
    }

    public function manageStaff(
        string $username,
        string $fullName,
        string $role,
        ?string $plainPassword = null,
        ?int $targetUserId = null,
        bool $isActive = true
    ): void {
        $this->pdo->query('BEGIN');
        try {
            if ($targetUserId === null) {
                $hash = password_hash((string) $plainPassword, PASSWORD_BCRYPT);
                $stmt = $this->pdo->prepare(
                    'CALL public.sp_create_user(:admin_id, :username, :hash, :full_name, :role, :user_id)'
                );
                $outId = null;
                $stmt->bindValue(':admin_id', $this->getUserId(), PDO::PARAM_INT);
                $stmt->bindValue(':username', $username, PDO::PARAM_STR);
                $stmt->bindValue(':hash', $hash, PDO::PARAM_STR);
                $stmt->bindValue(':full_name', $fullName, PDO::PARAM_STR);
                $stmt->bindValue(':role', $role, PDO::PARAM_STR);
                $stmt->bindParam(':user_id', $outId, PDO::PARAM_INT | PDO::PARAM_INPUT_OUTPUT, 12);
                $stmt->execute();
            } else {
                $hash = ($plainPassword !== null && $plainPassword !== '')
                    ? password_hash($plainPassword, PASSWORD_BCRYPT)
                    : null;
                $stmt = $this->pdo->prepare(
                    'CALL public.sp_update_user(:admin_id, :user_id, :full_name, :role, :active, :hash)'
                );
                $stmt->execute([
                    ':admin_id' => $this->getUserId(),
                    ':user_id' => $targetUserId,
                    ':full_name' => $fullName,
                    ':role' => $role,
                    ':active' => $isActive,
                    ':hash' => $hash,
                ]);
            }
            $this->pdo->query('COMMIT');
        } catch (\Throwable $e) {
            $this->pdo->query('ROLLBACK');
            throw $e;
        }
    }

    public function updateGCashQR(string $uploadedTmpPath, string $targetQrPath): bool
    {
        $dir = dirname($targetQrPath);
        if (!is_dir($dir) && !mkdir($dir, 0775, true) && !is_dir($dir)) {
            return false;
        }
        return move_uploaded_file($uploadedTmpPath, $targetQrPath);
    }

    public function viewReports(string $date): array
    {
        $stmt = $this->pdo->prepare('SELECT * FROM public.fn_daily_sales(:p_date)');
        $stmt->execute([':p_date' => $date]);
        return $stmt->fetchAll(PDO::FETCH_ASSOC);
    }

    /** @return array<int, array<string, mixed>> */
    public function listStaff(): array
    {
        return $this->pdo->query('SELECT * FROM public.fn_list_users()')->fetchAll(PDO::FETCH_ASSOC);
    }
    /** @return int[] user_ids of sign-ups still waiting for approval */
    public function pendingStaffIds(): array
    {
        $rows = $this->pdo->query('SELECT user_id FROM public.fn_list_pending_user_ids()')->fetchAll(PDO::FETCH_COLUMN);
        return array_map('intval', $rows);
    }
    /** One row: order_count, gross_sales, avg_order, cash_sales, gcash_sales, cancelled_count, cancelled_amount. */
    public function salesSummary(string $from, string $to): array
    {
        return $this->reportRows('SELECT * FROM public.fn_sales_summary(:f, :t)', $from, $to)[0] ?? [];
    }

    /** @return array<int, array<string, mixed>> order_date, order_count, total_sales */
    public function salesByDay(string $from, string $to): array
    {
        return $this->reportRows('SELECT * FROM public.fn_sales_by_day(:f, :t)', $from, $to);
    }

    /** @return array<int, array<string, mixed>> cashier, order_count, total_sales */
    public function salesByCashier(string $from, string $to): array
    {
        return $this->reportRows('SELECT * FROM public.fn_sales_by_cashier(:f, :t)', $from, $to);
    }

    /** @return array<int, array<string, mixed>> item_id, item_name, qty_sold, sales */
    public function bestSellers(string $from, string $to, int $limit = 10): array
    {
        return $this->reportRows('SELECT * FROM public.fn_best_sellers(:f, :t, :n)', $from, $to, [':n' => $limit]);
    }

    /** @return array<int, array<string, mixed>> item_name, qty_sold, sales */
    public function madeToOrderSales(string $from, string $to): array
    {
        return $this->reportRows('SELECT * FROM public.fn_mto_sales(:f, :t)', $from, $to);
    }

    /** @return array<int, array<string, mixed>> */
    private function reportRows(string $sql, string $from, string $to, array $extra = []): array
    {
        $stmt = $this->pdo->prepare($sql);
        $stmt->execute([':f' => $from, ':t' => $to] + $extra);
        return $stmt->fetchAll(PDO::FETCH_ASSOC);
    }

    public function backupDatabase(string $outputFilePath): int
    {
        $cmd = sprintf('pg_dump -d orderly > %s 2>&1', escapeshellarg($outputFilePath));
        exec($cmd, $output, $exitCode);
        return $exitCode;
    }

    public function restoreDatabase(string $sqlFilePath): int
    {
        $cmd = sprintf('psql -d orderly -f %s 2>&1', escapeshellarg($sqlFilePath));
        exec($cmd, $output, $exitCode);
        return $exitCode;
    }
}
