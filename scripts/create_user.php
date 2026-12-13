<?php
declare(strict_types=1);

/*
 * Create (or reset) a user from the command line. Needed once to make the first admin,
 * because only an admin can create accounts from the Staff page.
 *
 *   php scripts/create_user.php <username> "<Full Name>" <admin|cashier>
 *
 * If the username already exists, its password / name / role are updated and the
 * account is re-activated — handy if an admin gets locked out.
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

require_once __DIR__ . '/../config/db_conn.php';

[, $username, $fullName, $role] = array_pad($argv, 4, null);

if ($username === null || $fullName === null || !in_array($role, ['admin', 'cashier'], true)) {
    fwrite(STDERR, "Usage: php scripts/create_user.php <username> \"<Full Name>\" <admin|cashier>\n");
    exit(1);
}
if (preg_match('/^[A-Za-z0-9_.-]{3,30}$/', $username) !== 1) {
    fwrite(STDERR, "Username must be 3-30 characters: letters, numbers, dot, dash or underscore.\n");
    exit(1);
}

$unix = DIRECTORY_SEPARATOR === '/';
echo 'Password (min 8 chars): ';
if ($unix) {
    shell_exec('stty -echo');
}
$password = rtrim((string) fgets(STDIN), "\r\n");
if ($unix) {
    shell_exec('stty echo');
    echo "\n";
}
if (strlen($password) < 8 || strlen($password) > 72) {
    fwrite(STDERR, "Password must be 8-72 characters.\n");
    exit(1);
}

/** @var PDO $pdo */
$hash = password_hash($password, PASSWORD_BCRYPT);

$find = $pdo->prepare('SELECT user_id FROM public.users WHERE username = :u');
$find->execute([':u' => $username]);
$id = $find->fetchColumn();

if ($id === false) {
    $pdo->prepare('INSERT INTO public.users (username, password_hash, full_name, role) VALUES (:u, :h, :n, :r)')
        ->execute([':u' => $username, ':h' => $hash, ':n' => $fullName, ':r' => $role]);
    echo "Created $role \"$username\".\n";
} else {
    $pdo->prepare('UPDATE public.users SET password_hash = :h, full_name = :n, role = :r, is_active = true WHERE user_id = :id')
        ->execute([':h' => $hash, ':n' => $fullName, ':r' => $role, ':id' => $id]);
    echo "Updated existing user \"$username\" (password reset, set to $role, re-activated).\n";
}
