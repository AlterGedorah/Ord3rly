<?php

declare(strict_types=1);

namespace Ord3rly\Models;

use PDO;

final class MenuItem
{
    private PDO $pdo;
    private int $itemId;
    private int $categoryId;
    private string $name;
    private float $price;
    private bool $isAvailable;
    private bool $isMadeToOrder;

    public function __construct(
        ?PDO $pdo = null,
        int $itemId = 0,
        int $categoryId = 0,
        string $name = '',
        float $price = 0.0,
        bool $isAvailable = true,
        bool $isMadeToOrder = false
    ) {
        $this->pdo = $pdo ?? $GLOBALS['pdo'];
        $this->itemId = $itemId;
        $this->categoryId = $categoryId;
        $this->name = $name;
        $this->price = $price;
        $this->isAvailable = $isAvailable;
        $this->isMadeToOrder = $isMadeToOrder;
    }

    public function setAvailability(bool $available, int $adminId = 1): void
    {
        $this->isAvailable = $available;
        if ($this->itemId > 0) {
            $this->save($adminId);
        }
    }

    public function save(int $adminId): void
    {
        $this->pdo->query('BEGIN');
        try {
            if ($this->itemId === 0) {
                $stmt = $this->pdo->prepare(
                    'CALL public.sp_create_menu_item(:user_id, :category_id, :name, :price, :mto, :item_id)'
                );
                $itemIdOut = null;
                $stmt->bindValue(':user_id', $adminId, PDO::PARAM_INT);
                $stmt->bindValue(':item_id', $this->itemId, PDO::PARAM_INT);
                $stmt->bindValue(':category_id', $this->categoryId, PDO::PARAM_INT);
                $stmt->bindValue(':name', $this->name, PDO::PARAM_STR);
                $stmt->bindValue(':price', $this->price, PDO::PARAM_STR);
                $stmt->bindValue(':available', $this->isAvailable, PDO::PARAM_BOOL);
                $stmt->bindValue(':mto', $this->isMadeToOrder, PDO::PARAM_BOOL);
                $stmt->execute();
                $this->itemId = (int) $itemIdOut;
            } else {
                $stmt = $this->pdo->prepare(
                    'CALL public.sp_update_menu_item(:user_id, :item_id, :category_id, :name, :price, :available, :mto)'
                );
                $stmt->execute([
                    ':user_id' => $adminId,
                    ':item_id' => $this->itemId,
                    ':category_id' => $this->categoryId,
                    ':name' => $this->name,
                    ':price' => $this->price,
                    ':available' => $this->isAvailable,
                    ':mto' => $this->isMadeToOrder,
                ]);
            }
            $this->pdo->query('COMMIT');
        } catch (\Throwable $e) {
            $this->pdo->query('ROLLBACK');
            throw $e;
        }
    }

    /** @return MenuItem[] */
    public static function listAvailable(?PDO $pdo = null): array
    {
        $db = $pdo ?? $GLOBALS['pdo'];
        $stmt = $db->query('SELECT * FROM public.fn_menu(NULL, true)');
        $items = [];
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $row) {
            $items[] = new self(
                pdo: $db,
                itemId: (int) $row['item_id'],
                categoryId: (int) $row['category_id'],
                name: (string) $row['name'],
                price: (float) $row['price'],
                isAvailable: (bool) $row['is_available'],
                isMadeToOrder: (bool) $row['is_made_to_order']
            );
        }
        return $items;
    }

    public function getItemId(): int
    {
        return $this->itemId;
    }
    public function getCategoryId(): int
    {
        return $this->categoryId;
    }
    public function getName(): string
    {
        return $this->name;
    }
    public function getPrice(): float
    {
        return $this->price;
    }
    public function isAvailable(): bool
    {
        return $this->isAvailable;
    }
    public function isMadeToOrder(): bool
    {
        return $this->isMadeToOrder;
    }
}
