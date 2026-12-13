<?php
declare(strict_types=1);

namespace Ord3rly\Models;

use PDO;

final class Cashier extends User
{
    /**
     * @param array<int, array{menuItem:MenuItem, quantity:int, note?:string}> $lineSpecs
     */
    public function createOrder(array $lineSpecs, Payment $payment): Order
    {
        $order = new Order($this->pdo, $this->getUserId());
        foreach ($lineSpecs as $spec) {
            $order->addItem(new OrderItem(
                menuItem: $spec['menuItem'],
                quantity: (int) $spec['quantity'],
                note: (string) ($spec['note'] ?? '')
            ));
        }
        $order->setPayment($payment);
        $order->save();
        return $order;
    }

    /**
     * @param array<int, array{item_id:int, quantity:int, note?:string}> $items
     */
    public function editOrder(int $orderId, array $items, ?float $cashGiven = null, ?string $gcashRef = null): void
    {
        $this->pdo->query('BEGIN');
        try {
            $stmt = $this->pdo->prepare(
                'CALL public.sp_update_order_items(:user_id, :order_id, CAST(:items AS jsonb), :cash_given, :gcash_ref)'
            );
            $stmt->execute([
                ':user_id' => $this->getUserId(),
                ':order_id' => $orderId,
                ':items' => json_encode($items, JSON_THROW_ON_ERROR),
                ':cash_given' => $cashGiven,
                ':gcash_ref' => $gcashRef,
            ]);
            $this->pdo->query('COMMIT');
        } catch (\Throwable $e) {
            $this->pdo->query('ROLLBACK');
            throw $e;
        }
    }

    public function cancelOrder(int $orderId, string $reason): void
    {
        $this->pdo->query('BEGIN');
        try {
            $stmt = $this->pdo->prepare('CALL public.sp_cancel_order(:user_id, :order_id, :reason)');
            $stmt->execute([
                ':user_id' => $this->getUserId(),
                ':order_id' => $orderId,
                ':reason' => $reason,
            ]);
            $this->pdo->query('COMMIT');
        } catch (\Throwable $e) {
            $this->pdo->query('ROLLBACK');
            throw $e;
        }
    }

    public function updateStatus(int $orderId, string $status): void
    {
        $this->pdo->query('BEGIN');
        try {
            $stmt = $this->pdo->prepare('CALL public.sp_update_order_status(:user_id, :order_id, :status)');
            $stmt->execute([
                ':user_id' => $this->getUserId(),
                ':order_id' => $orderId,
                ':status' => $status,
            ]);
            $this->pdo->query('COMMIT');
        } catch (\Throwable $e) {
            $this->pdo->query('ROLLBACK');
            throw $e;
        }
    }

    public function reprintTicket(int $orderId): Ticket
    {
        $this->pdo->query('BEGIN');
        try {
            $stmt = $this->pdo->prepare('CALL public.sp_reprint_ticket(:user_id, :order_id, :ticket_id)');
            $ticketIdOut = null;
            $stmt->bindValue(':user_id', $this->getUserId(), PDO::PARAM_INT);
            $stmt->bindValue(':order_id', $orderId, PDO::PARAM_INT);
            $stmt->bindParam(':ticket_id', $ticketIdOut, PDO::PARAM_INT | PDO::PARAM_INPUT_OUTPUT, 20);
            $stmt->execute();
            $this->pdo->query('COMMIT');
        } catch (\Throwable $e) {
            $this->pdo->query('ROLLBACK');
            throw $e;
        }

        return new Ticket(
            pdo: $this->pdo,
            ticketId: (int) $ticketIdOut,
            orderId: $orderId,
            isReprint: true,
            printStatus: 'pending'
        );
    }

    public function getActiveOrders(): array
    {
        $stmt = $this->pdo->query('SELECT * FROM public.fn_active_orders()');
        return $stmt->fetchAll(PDO::FETCH_ASSOC);
    }
}
?>