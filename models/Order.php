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
                    ':reason' => (string) $reason,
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

        $this->pdo->query('BEGIN');
        try {
            $stmt = $this->pdo->prepare(
                'CALL public.sp_create_order(:cashier_id, CAST(:items AS jsonb), :method, :cash_given, :gcash_ref, :order_id, :order_no, :ticket_id)'
            );

            $orderIdOut = null;
            $orderNoOut = null;
            $ticketIdOut = null;

            $stmt->bindValue(':cashier_id', $this->cashierId, PDO::PARAM_INT);
            $stmt->bindValue(':items', $jsonItems, PDO::PARAM_STR);
            $stmt->bindValue(':method', $this->payment->getMethod(), PDO::PARAM_STR);
            $stmt->bindValue(
                ':cash_given',
                $this->payment->getCashGiven(),
                $this->payment->getCashGiven() === null ? PDO::PARAM_NULL : PDO::PARAM_STR
            );
            $stmt->bindValue(
                ':gcash_ref',
                $this->payment->getGcashRefNo(),
                $this->payment->getGcashRefNo() === null ? PDO::PARAM_NULL : PDO::PARAM_STR
            );
            $stmt->bindParam(':order_id', $orderIdOut, PDO::PARAM_INT | PDO::PARAM_INPUT_OUTPUT, 20);
            $stmt->bindParam(':order_no', $orderNoOut, PDO::PARAM_INT | PDO::PARAM_INPUT_OUTPUT, 20);
            $stmt->bindParam(':ticket_id', $ticketIdOut, PDO::PARAM_INT | PDO::PARAM_INPUT_OUTPUT, 20);
            $stmt->execute();

            $this->pdo->query('COMMIT');
        } catch (\Throwable $e) {
            $this->pdo->query('ROLLBACK');
            throw $e;
        }

        $orderStmt = $this->pdo->query(
            "SELECT order_id, order_no, created_at
             FROM public.orders
             WHERE order_date = ((now() AT TIME ZONE 'Asia/Manila')::date)
             ORDER BY order_id DESC
             LIMIT 1"
        );
        $latestOrder = $orderStmt->fetch(PDO::FETCH_ASSOC);

        $this->orderId = $latestOrder ? (int) $latestOrder['order_id'] : (int) $orderIdOut;
        $this->orderNo = $latestOrder ? (int) $latestOrder['order_no'] : (int) $orderNoOut;
        $this->createdAt = $latestOrder ? (string) $latestOrder['created_at'] : date('Y-m-d H:i:s');
        $this->totalAmount = $total;

        $ticketStmt = $this->pdo->prepare(
            'SELECT ticket_id FROM public.tickets WHERE order_id = :order_id ORDER BY ticket_id DESC LIMIT 1'
        );
        $ticketStmt->execute([':order_id' => $this->orderId]);
        $latestTicketId = $ticketStmt->fetchColumn();
        $resolvedTicketId = $latestTicketId !== false ? (int) $latestTicketId : (int) $ticketIdOut;

        $this->tickets[] = new Ticket(
            pdo: $this->pdo,
            ticketId: $resolvedTicketId,
            orderId: $this->orderId,
            isReprint: false,
            printStatus: 'pending'
        );

        return true;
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