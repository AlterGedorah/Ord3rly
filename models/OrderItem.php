<?php
declare(strict_types=1);

namespace Ord3rly\Models;

final class OrderItem
{
    private int $orderItemId;
    private int $quantity;
    private float $unitPrice;
    private string $note;
    private MenuItem $menuItem;

    public function __construct(
        MenuItem $menuItem,
        int $quantity,
        ?float $unitPrice = null,
        string $note = '',
        int $orderItemId = 0
    ) {
        $this->menuItem = $menuItem;
        $this->quantity = $quantity;
        $this->unitPrice = $unitPrice ?? $menuItem->getPrice();
        $this->note = mb_substr($note, 0, 100);
        $this->orderItemId = $orderItemId;
    }

    public function subtotal(): float
    {
        return round($this->quantity * $this->unitPrice, 2);
    }

    public function toPayload(): array
    {
        return [
            'item_id' => $this->menuItem->getItemId(),
            'quantity' => $this->quantity,
            'note' => $this->note,
        ];
    }

    public function getOrderItemId(): int
    {
        return $this->orderItemId;
    }
    public function getQuantity(): int
    {
        return $this->quantity;
    }
    public function getUnitPrice(): float
    {
        return $this->unitPrice;
    }
    public function getNote(): string
    {
        return $this->note;
    }
    public function getMenuItem(): MenuItem
    {
        return $this->menuItem;
    }
}
?>