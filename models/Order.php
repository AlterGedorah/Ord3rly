<?php
declare(strict_types=1);

namespace Ord3rly\Models;

use PDO;

final class Order
{
    private PDO $pdo;
    private int $orderId = 0;
    private int $orderNo = 0;
    private string $createdAt = '';
    private string $status = 'pending';
    private float $totalAmount = 0.0;
    private ?string $cancelReason = null;

    /** @var OrderItem[] */
    private array $items = [];
    private ?Payment $payment = null;

    /** @var Ticket[] */
    private array $tickets = [];

    public function __construct(
        ?PDO $pdo = null,
        private readonly int $cashierId = 1
    ) {
        $this->pdo = $pdo ?? $GLOBALS['pdo'];
    }

    public function addItem(OrderItem $item): void
    {
        $this->items[] = $item;
        $this->totalAmount = $this->computeTotal();
    }

    public function setPayment(Payment $payment): void
    {
        $this->payment = $payment;
    }

    public function computeTotal(): float
    {
        $sum = 0.0;
        foreach ($this->items as $item) {
            $sum += $item->subtotal();
        }
        return round($sum, 2);
    }

    public function setStatus(string $status, int $userId, ?string $reason = null): void
    {
        if ($this->orderId <= 0) {
            throw new \RuntimeException('Order must be saved before changing status.');
        }

        $this->pdo->query('BEGIN');
        try {
            if ($status === 'cancelled') {
                $stmt = $this->pdo->prepare('CALL public.sp_cancel_order(:user_id, :order_id, :reason)');
                $stmt->execute([
                    ':user_id' => $userId,
                    ':order_id' => $this->orderId,
                    ':reason' => $reason,
                ]);
                $this->cancelReason = $reason;
            } else {
                $stmt = $this->pdo->prepare('CALL public.sp_update_order_status(:user_id, :order_id, :status)');
                $stmt->execute([
                    ':user_id' => $userId,
                    ':order_id' => $this->orderId,
                    ':status' => $status,
                ]);
            }
            $this->pdo->query('COMMIT');
            $this->status = $status;
        } catch (\Throwable $e) {
            $this->pdo->query('ROLLBACK');
            throw $e;
        }
    }

    public function save(): bool
    {
        if ($this->items === []) {
            throw new \InvalidArgumentException('Order needs at least one item.');
        }
        if (!$this->payment instanceof Payment) {
            throw new \InvalidArgumentException('Payment details are required.');
        }

        $total = $this->computeTotal();
        if ($this->payment->getMethod() === 'cash' && $this->payment->getCashGiven() !== null) {
            $this->payment->computeChange($total);
        }

        $payload = array_map(static fn(OrderItem $i): array => $i->toPayload(), $this->items);
        $jsonItems = json_encode($payload, JSON_THROW_ON_ERROR);
        $cashGiven = $this->payment->getCashGiven();
        $gcashRefNo = $this->payment->getGcashRefNo();

        $orderId = null;
        $orderNo = null;
        $ticketId = null;

        $this->pdo->beginTransaction();
        try {
            $stmt = $this->pdo->prepare(
                'CALL public.sp_create_order(:cashier_id, CAST(:items AS jsonb), :method, :cash_given, :gcash_ref, :order_id, :order_no, :ticket_id)'
            );
            $stmt->bindValue(':cashier_id', $this->cashierId, PDO::PARAM_INT);
            $stmt->bindValue(':items', $jsonItems, PDO::PARAM_STR);
            $stmt->bindValue(':method', $this->payment->getMethod(), PDO::PARAM_STR);
            $stmt->bindValue(':cash_given', $cashGiven, $cashGiven === null ? PDO::PARAM_NULL : PDO::PARAM_STR);
            $stmt->bindValue(':gcash_ref', $gcashRefNo, $gcashRefNo === null ? PDO::PARAM_NULL : PDO::PARAM_STR);
            $stmt->bindParam(':order_id', $orderId, PDO::PARAM_INT | PDO::PARAM_INPUT_OUTPUT, 20);
            $stmt->bindParam(':order_no', $orderNo, PDO::PARAM_STR | PDO::PARAM_INPUT_OUTPUT, 64);
            $stmt->bindParam(':ticket_id', $ticketId, PDO::PARAM_INT | PDO::PARAM_INPUT_OUTPUT, 20);
            $stmt->execute();

            // Fallback only if pdo_pgsql leaves OUT params null after CALL:
            if (!$orderId) {
                $orderId = (int) $this->pdo->query("SELECT currval(pg_get_serial_sequence('orders', 'order_id'))")->fetchColumn();
            }
            if ($orderId > 0 && (!$orderNo || !$this->createdAt)) {
                $metaStmt = $this->pdo->prepare('SELECT order_no, created_at FROM orders WHERE order_id = :order_id');
                $metaStmt->execute([':order_id' => $orderId]);
                $metaRow = $metaStmt->fetch(PDO::FETCH_ASSOC);
                if ($metaRow !== false) {
                    if (!$orderNo && isset($metaRow['order_no'])) {
                        $orderNo = $metaRow['order_no'];
                    }
                    if (!$this->createdAt && isset($metaRow['created_at'])) {
                        $this->createdAt = (string) $metaRow['created_at'];
                    }
                }
            }
            if (!$ticketId && $orderId > 0) {
                $ticketStmt = $this->pdo->prepare('SELECT ticket_id FROM tickets WHERE order_id = :order_id ORDER BY ticket_id DESC LIMIT 1');
                $ticketStmt->execute([':order_id' => $orderId]);
                $ticketId = (int) $ticketStmt->fetchColumn();
            }

            if ($orderId <= 0 || $ticketId <= 0) {
                throw new \RuntimeException('Failed to resolve created order or ticket ID.');
            }

            $this->pdo->commit();
        } catch (\Throwable $e) {
            if ($this->pdo->inTransaction()) {
                $this->pdo->rollBack();
            }
            throw $e;
        }

        $this->orderId = $orderId;
        $this->orderNo = (int) $orderNo;
        $this->tickets[] = new Ticket(
            pdo: $this->pdo,
            ticketId: $ticketId,
            orderId: $orderId,
            isReprint: false,
            printStatus: 'pending'
        );

        return true;
    }
    public static function find(PDO $pdo, int $orderId): ?self
    {
        if ($orderId <= 0) {
            return null;
        }
        $stmt = $pdo->prepare(
            'SELECT order_id, cashier_id, order_no, created_at, status, total_amount, cancel_reason
         FROM public.orders WHERE order_id = :order_id'
        );
        $stmt->execute([':order_id' => $orderId]);
        $row = $stmt->fetch(PDO::FETCH_ASSOC);
        if ($row === false) {
            return null;
        }

        $order = new self($pdo, (int) $row['cashier_id']);
        $order->orderId = (int) $row['order_id'];
        $order->orderNo = (int) $row['order_no'];
        $order->createdAt = (string) $row['created_at'];
        $order->status = (string) $row['status'];
        $order->totalAmount = (float) $row['total_amount'];
        $order->cancelReason = $row['cancel_reason'] !== null ? (string) $row['cancel_reason'] : null;
        return $order;
    }

    public function cancel(int $userId, ?string $reason = null): void
    {
        if ($this->orderId <= 0) {
            throw new \RuntimeException('Order must be saved before cancelling.');
        }
        if (!in_array($this->status, ['pending', 'preparing'], true)) {
            throw new \DomainException('Order can only be cancelled before it is ready.');
        }

        $cleanReason = $reason !== null && trim($reason) !== '' ? trim($reason) : null;
        $this->setStatus('cancelled', $userId, $cleanReason);
        $this->cancelReason = $cleanReason;
    }
    public function getOrderId(): int
    {
        return $this->orderId;
    }
    public function getOrderNo(): int
    {
        return $this->orderNo;
    }
    public function getCreatedAt(): string
    {
        return $this->createdAt;
    }
    public function getStatus(): string
    {
        return $this->status;
    }
    public function getTotalAmount(): float
    {
        return $this->totalAmount;
    }
    /** @return OrderItem[] */
    public function getItems(): array
    {
        return $this->items;
    }
    public function getPayment(): ?Payment
    {
        return $this->payment;
    }
    /** @return Ticket[] */
    public function getTickets(): array
    {
        return $this->tickets;
    }
}
?>