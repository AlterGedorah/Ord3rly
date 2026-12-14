<?php
declare(strict_types=1);

namespace Ord3rly\Models;

final class Payment
{
    private string $method;
    private string $status;
    private ?float $cashGiven;
    private ?string $gcashRefNo;

    public function __construct(
        string $method = 'cash',
        ?float $cashGiven = null,
        ?string $gcashRefNo = null,
        string $status = 'unpaid'
    ) {
        $this->method = strtolower($method);
        $this->cashGiven = $cashGiven;
        $this->gcashRefNo = $gcashRefNo !== null && trim($gcashRefNo) !== '' ? trim($gcashRefNo) : null;
        $this->status = $status;
    }

    public function computeChange(float $totalAmount): float
    {
        if ($this->method !== 'cash' || $this->cashGiven === null) {
            return 0.0;
        }
        if ($this->cashGiven < $totalAmount) {
            throw new \InvalidArgumentException('Cash given is lower than total amount.');
        }
        return round($this->cashGiven - $totalAmount, 2);
    }

    public function getMethod(): string
    {
        return $this->method;
    }
    public function getStatus(): string
    {
        return $this->status;
    }
    public function getCashGiven(): ?float
    {
        return $this->cashGiven;
    }
    public function getGcashRefNo(): ?string
    {
        return $this->gcashRefNo;
    }
}
?>