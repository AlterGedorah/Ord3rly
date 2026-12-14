<?php
declare(strict_types=1);

require_once __DIR__ . '/../config/auth.php';

// POST + CSRF so a stray link or image can't sign someone out.
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    auth_clear();
    header('Location: login.php');
    exit;
}

header('Location: index.php');
