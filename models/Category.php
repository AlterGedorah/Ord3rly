<?php
declare(strict_types=1);

namespace Ord3rly\Models;

use PDO;

final class Category
{
    private PDO $pdo;
    private int $categoryId;
    private string $name;

    public function __construct(
        ?PDO $pdo = null,
        int $categoryId = 0,
        string $name = ''
    ) {
        $this->pdo = $pdo ?? $GLOBALS['pdo'];
        $this->categoryId = $categoryId;
        $this->name = $name;
    }

    public function addItem(
        int $adminId,
        string $itemName,
        float $price,
        bool $isMadeToOrder = false
    ): MenuItem {
        $item = new MenuItem(
            pdo: $this->pdo,
            categoryId: $this->categoryId,
            name: $itemName,
            price: $price,
            isAvailable: true,
            isMadeToOrder: $isMadeToOrder
        );
        $item->save($adminId);
        return $item;
    }

    public function getCategoryId(): int
    {
        return $this->categoryId;
    }
    public function getName(): string
    {
        return $this->name;
    }
}
?>