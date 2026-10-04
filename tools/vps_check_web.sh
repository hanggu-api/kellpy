#!/bin/bash
# Verifica o que a VPS tem para subir uma interface web de banco
echo "=== Verificando ambiente da VPS ==="
echo ""

echo "[1] Verificando se psql está disponível no host:"
which psql 2>/dev/null && psql --version || echo "  psql não instalado no host"

echo ""
echo "[2] Verificando PHP:"
which php 2>/dev/null && php -v | head -1 || echo "  PHP não instalado"

echo ""
echo "[3] Verificando nginx:"
which nginx 2>/dev/null && nginx -v 2>&1 || echo "  nginx não instalado"

echo ""
echo "[4] Verificando apache2/httpd:"
which apache2 2>/dev/null && echo "  apache2 instalado" || which httpd 2>/dev/null && echo "  httpd instalado" || echo "  Apache não instalado"

echo ""
echo "[5] Verificando docker (pgweb dentro do container):"
docker --version 2>/dev/null || echo "  docker não disponível"

echo ""
echo "[6] Portas expostas na VPS (netstat/ss):"
which ss 2>/dev/null && ss -tlnp | grep -E ':(80|443|5432|8080|8081|3001|9000)\b' || echo "  ss não disponível"

echo ""
echo "[7] firewall (ufw iptables):"
which ufw 2>/dev/null && ufw status || which iptables 2>/dev/null && iptables -L -n | head -10 || echo "  sem firewall detectado"

echo ""
echo "[8] processos rodando:"
ps aux | grep -E 'nginx|apache|php|fpm|postgres' | grep -v grep | head -10 || echo "  nada relevante"

echo ""
echo "[9] espaço disponível:"
df -h / 2>/dev/null | tail -1 || echo "  df não disponível"

echo ""
echo "[10] Docker containers relacionados:"
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}" 2>/dev/null || echo "  docker ps falhou"
