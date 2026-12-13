<?php

$host = "127.0.0.1";
$port = "5432";
$dbname = "orderly";
$user = "postgres";
$password = "3205";

$dsn = "pgsql:host=$host;port=$port;dbname=$dbname";

try {
    $pdo = new PDO($dsn, $user, $password, [
        PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
    ]);

    $GLOBALS['pdo'] = $pdo;

} catch (PDOException $e) {
    die("Database connection failed: " . $e->getMessage());
}

function executeQuery($query, $params = [])
{
    $pdo = $GLOBALS['pdo'];

    $stmt = $pdo->prepare($query);
    $stmt->execute($params);

    return $stmt;
}