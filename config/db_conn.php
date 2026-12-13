<?php
$host = "127.0.0.1";
$port = "5432";
$dbname = "orderly";
$user = "postgres";
$password = "1234";

$dsn = "pgsql:host=$host;port=$port;dbname='$dbname'";

try {
    $pdo = new PDO($dsn, $user, $password, [
        PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
    ]);
    ;
} catch (PDOException $e) {
    echo "Database connection failed: " . $e->getMessage();
}

function executeQuery($query, $params = [])
{
    $conn = $GLOBALS['conn'];

    $stmt = $conn->prepare($query);
    $stmt->execute($params);

    return $stmt;
}
?>