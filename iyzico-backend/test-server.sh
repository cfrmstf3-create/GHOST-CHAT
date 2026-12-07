#!/bin/bash
# Test script for FEAT-002 verification

cd /home/kpojk/Masaüstü/GHOST-CHAT-main/iyzico-backend

echo "=== Starting server ==="
NODE_ENV=development node server.js &
SERVER_PID=$!
echo "Server PID: $SERVER_PID"

# Wait for server to start
sleep 3

# Check if server is running
if ! kill -0 $SERVER_PID 2>/dev/null; then
    echo "❌ Server failed to start"
    exit 1
fi

echo ""
echo "=== Test 1: Health check with security headers ==="
curl -s -I http://localhost:3000/ 2>&1

echo ""
echo "=== Test 2: Create payment without auth (should return 401) ==="
curl -s -X POST http://localhost:3000/create-payment \
  -H 'Content-Type: application/json' \
  -d '{"planId":"monthly","userId":"test123"}' 2>&1

echo ""
echo "=== Test 3: Rate limiting - send multiple requests ==="
for i in {1..35}; do
  curl -s http://localhost:3000/ > /dev/null
  if [[ $i -eq 31 ]]; then
    echo "Request 31 (should hit rate limit):"
    curl -s http://localhost:3000/ 2>&1
  fi
done

echo ""
echo "=== Test 4: Check supporter without auth (should return 401) ==="
curl -s -X POST http://localhost:3000/check-supporter \
  -H 'Content-Type: application/json' \
  -d '{"userId":"test123"}' 2>&1

# Cleanup
echo ""
echo "=== Cleanup ==="
kill $SERVER_PID
echo "Server stopped"
