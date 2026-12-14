<?php
declare(strict_types=1);

namespace Ord3rly\Models;

use PDO;

class User
{
    /** A valid bcrypt hash that matches nothing we care about (used only to equalise login timing). */
    private const DUMMY_HASH = '$2y$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi';

    protected PDO $pdo;
    protected int $userId;
    protected string $username;
    protected string $passwordHash;
    protected bool $isActive;
    protected string $fullName = '';
    protected string $role = '';

    public function __construct(
        ?PDO $pdo = null,
        int $userId = 0,
        string $username = '',
        string $passwordHash = '',
        bool $isActive = true,
        string $fullName = '',
        string $role = ''
    ) {
        $this->pdo = $pdo ?? $GLOBALS['pdo'];
        $this->userId = $userId;
        $this->username = $username;
        $this->passwordHash = $passwordHash;
        $this->isActive = $isActive;
        $this->fullName = $fullName;
        $this->role = $role;
    }

    public function login(string $username, string $password): bool
    {
        $stmt = $this->pdo->prepare('SELECT * FROM public.fn_get_login(:username)');
        $stmt->execute([':username' => $username]);
        $row = $stmt->fetch(PDO::FETCH_ASSOC);

        // Always run one bcrypt check, even for unknown usernames, so response time
        // does not reveal which usernames exist.
        $hash = $row ? (string) $row['password_hash'] : self::DUMMY_HASH;
        $ok = password_verify($password, $hash);
        if (!$row || !$ok) {
            return false;
        }

        $this->userId = (int) $row['user_id'];
        $this->username = $username;
        $this->passwordHash = (string) $row['password_hash'];
        $this->fullName = (string) $row['full_name'];
        $this->role = (string) $row['role'];
        $this->isActive = true;

        $this->pdo->query('BEGIN');
        try {
            $logStmt = $this->pdo->prepare('CALL public.sp_log_login(:user_id)');
            $logStmt->execute([':user_id' => $this->userId]);
            $this->pdo->query('COMMIT');
        } catch (\Throwable $e) {
            $this->pdo->query('ROLLBACK');
            throw $e;
        }

        return true;
    }

    public function logout(): void
    {
        if (session_status() === PHP_SESSION_ACTIVE) {
            $_SESSION = [];
            session_destroy();
        }
        $this->userId = 0;
    }

    public function getUserId(): int
    {
        return $this->userId;
    }
    public function getFullName(): string
    {
        return $this->fullName !== '' ? $this->fullName : $this->username;
    }
    public function getRole(): string
    {
        return $this->role;
    }
}
?>