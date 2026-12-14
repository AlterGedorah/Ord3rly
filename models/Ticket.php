<?php
declare(strict_types=1);

namespace Ord3rly\Models;

use PDO;

final class Ticket
{
    private const WIDTH = 32;
    private const ESC_INIT = "\x1B\x40";

    private PDO $pdo;
    private int $ticketId;
    private int $orderId;
    private bool $isReprint;
    private string $printStatus;
    private string $rawbtUrl = '';
    private string $plainText = '';

    public function __construct(
        ?PDO $pdo = null,
        int $ticketId = 0,
        int $orderId = 0,
        bool $isReprint = false,
        string $printStatus = 'pending',
        private readonly string $storeName = 'JAME CANTEEN'
    ) {
        $this->pdo = $pdo ?? $GLOBALS['pdo'];
        $this->ticketId = $ticketId;
        $this->orderId = $orderId;
        $this->isReprint = $isReprint;
        $this->printStatus = $printStatus;
    }

    public function buildReceiptText(
        int $orderNo,
        string $orderTime,
        string $cashier,
        array $orderItems,
        float $totalAmount,
        ?Payment $payment = null
    ): string {
        $out = $this->center($this->storeName) . "\n";
        if ($this->isReprint) {
            $out .= $this->center('*** REPRINT ***') . "\n";
        }
        $out .= $this->padRight('Order: #' . $orderNo) . "\n";
        $out .= $this->padRight('Cashier: ' . $cashier) . "\n";
        // shortcut: uses current server clock if caller omits orderTime; pass DB timestamp when available
        $displayTime = trim($orderTime) !== '' ? trim($orderTime) : date('Y-m-d H:i:s');
        $out .= $this->padRight('Time: ' . substr($displayTime, 0, 19)) . "\n";
        $out .= str_repeat('-', self::WIDTH) . "\n";

        foreach ($orderItems as $item) {
            if ($item instanceof OrderItem) {
                $name = $item->getMenuItem()->getName();
                $qty = $item->getQuantity();
                $sub = number_format($item->subtotal(), 2);
                $note = $item->getNote();
            } else {
                $name = (string) ($item['item_name'] ?? '');
                $qty = (int) ($item['quantity'] ?? 1);
                $sub = isset($item['subtotal']) ? number_format((float) $item['subtotal'], 2) : '';
                $note = (string) ($item['note'] ?? '');
            }

            $itemLines = $this->formatTicketItemLines($name, $qty, $sub);
            foreach ($itemLines as $line) {
                $out .= $line . "\n";
            }

            foreach ($this->formatTicketNoteLines($note) as $noteLine) {
                $out .= $noteLine . "\n";
            }
        }

        $out .= str_repeat('-', self::WIDTH) . "\n";
        $out .= $this->alignLeftRight('TOTAL:', number_format($totalAmount, 2)) . "\n";

        if ($payment instanceof Payment) {
            $out .= $this->padRight('Pay: ' . strtoupper($payment->getMethod())) . "\n";
            if ($payment->getMethod() === 'cash') {
                $cashGiven = $payment->getCashGiven() ?? 0.0;
                $change = $payment->getCashGiven() !== null
                    ? $payment->computeChange($totalAmount)
                    : max(0.0, $cashGiven - $totalAmount);
                $out .= $this->alignLeftRight('Cash:', number_format($cashGiven, 2)) . "\n";
                $out .= $this->alignLeftRight('Change:', number_format($change, 2)) . "\n";
            } elseif ($payment->getMethod() === 'gcash' && $payment->getGcashRefNo() !== null) {
                $out .= $this->padRight('Ref: ' . $payment->getGcashRefNo()) . "\n";
            }
        }

        $out .= "\n" . $this->center('Thank you!') . "\n\n\n";
        $this->plainText = $out;
        $this->rawbtUrl = 'rawbt:base64,' . base64_encode(self::ESC_INIT . $out);

        return $out;
    }
    public function print(int $userId = 1): bool
    {
        if ($this->rawbtUrl === '') {
            return false;
        }
        $this->updatePrintStatus($userId, 'pending');
        return true;
    }

    public function retry(int $userId = 1): bool
    {
        if ($this->rawbtUrl === '') {
            return false;
        }
        $this->updatePrintStatus($userId, 'pending');
        return true;
    }

    public function updatePrintStatus(int $userId, string $status): void
    {
        $this->printStatus = $status;
        if ($this->ticketId > 0) {
            $this->pdo->query('BEGIN');
            try {
                $stmt = $this->pdo->prepare('CALL public.sp_set_print_status(:user_id, :ticket_id, :status)');
                $stmt->execute([
                    ':user_id' => $userId,
                    ':ticket_id' => $this->ticketId,
                    ':status' => $status,
                ]);
                $this->pdo->query('COMMIT');
            } catch (\Throwable $e) {
                $this->pdo->query('ROLLBACK');
                throw $e;
            }
        }
    }

    public function getRawbtUrl(): string
    {
        return $this->rawbtUrl;
    }
    public function getPlainText(): string
    {
        return $this->plainText;
    }
    public function getTicketId(): int
    {
        return $this->ticketId;
    }
    public function getPrintStatus(): string
    {
        return $this->printStatus;
    }

    private function center(string $text): string
    {
        $text = mb_substr($text, 0, self::WIDTH);
        $len = mb_strlen($text);
        $leftPad = intdiv(max(0, self::WIDTH - $len), 2);
        return str_pad(str_repeat(' ', $leftPad) . $text, self::WIDTH);
    }

    private function padRight(string $text): string
    {
        return str_pad(mb_substr($text, 0, self::WIDTH), self::WIDTH);
    }

    private function alignLeftRight(string $left, string $right): string
    {
        $rightLen = mb_strlen($right);
        $maxLeft = max(1, self::WIDTH - $rightLen - 1);
        $leftCut = mb_substr($left, 0, $maxLeft);
        $spaces = max(1, self::WIDTH - mb_strlen($leftCut) - $rightLen);
        return $leftCut . str_repeat(' ', $spaces) . $right;
    }

    private function formatTicketItemLines(string $name, int $qty, string $subtotal): array
    {
        $qtyTag = ' x' . max(1, $qty);
        $cleanName = trim($name);
        $firstLineBudget = max(8, self::WIDTH - strlen($qtyTag) - ($subtotal !== '' ? (strlen($subtotal) + 1) : 0));
        $wrapped = explode("\n", wordwrap($cleanName, $firstLineBudget, "\n", true));

        $lines = [];
        $firstLeft = ($wrapped[0] ?? '') . $qtyTag;
        $lines[] = $subtotal !== ''
            ? $this->alignLeftRight($firstLeft, $subtotal)
            : $this->padRight($firstLeft);

        $restName = trim(implode(' ', array_slice($wrapped, 1)));
        if ($restName !== '') {
            foreach (explode("\n", wordwrap($restName, self::WIDTH - 2, "\n", true)) as $extraLine) {
                $lines[] = $this->padRight('  ' . $extraLine);
            }
        }

        return $lines;
    }

    /**
     * @return list<string>
     */
    private function formatTicketNoteLines(string $note): array
    {
        $clean = trim($note);
        if ($clean === '') {
            return [];
        }
        $wrapped = explode("\n", wordwrap('  * ' . $clean, self::WIDTH, "\n", true));
        return array_map(fn(string $line): string => $this->padRight($line), $wrapped);
    }
}