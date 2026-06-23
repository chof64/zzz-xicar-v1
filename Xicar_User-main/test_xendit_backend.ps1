# ==========================================
# XENDIT BACKEND TEST SCRIPT
# ==========================================
# Tests all Xendit payment endpoints
# Run in PowerShell: .\test_xendit_backend.ps1
# ==========================================

Write-Host "`n========================================" -ForegroundColor Cyan
Write-Host "  XENDIT BACKEND TESTING SUITE" -ForegroundColor Cyan
Write-Host "========================================`n" -ForegroundColor Cyan

$baseUrl = "https://xenditpaymentgateawaywebhook-1.onrender.com"
$backendUrl = "https://xicar-payment-backend.onrender.com"

# Test counter
$totalTests = 0
$passedTests = 0

function Test-Endpoint {
    param(
        [string]$Name,
        [string]$Url,
        [string]$Method = "GET",
        [hashtable]$Body = $null
    )
    
    $global:totalTests++
    Write-Host "`n[$global:totalTests] Testing: $Name" -ForegroundColor Yellow
    Write-Host "URL: $Url" -ForegroundColor Gray
    
    try {
        if ($Body) {
            $jsonBody = $Body | ConvertTo-Json -Depth 10
            Write-Host "Body: $jsonBody" -ForegroundColor Gray
            
            $response = Invoke-RestMethod -Uri $Url -Method $Method -Body $jsonBody -ContentType "application/json" -ErrorAction Stop
        } else {
            $response = Invoke-RestMethod -Uri $Url -Method $Method -ErrorAction Stop
        }
        
        Write-Host "✅ PASSED" -ForegroundColor Green
        Write-Host "Response:" -ForegroundColor Green
        $response | ConvertTo-Json -Depth 5 | Write-Host -ForegroundColor Green
        $global:passedTests++
        return $true
    }
    catch {
        Write-Host "❌ FAILED" -ForegroundColor Red
        Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
        if ($_.ErrorDetails.Message) {
            Write-Host "Details: $($_.ErrorDetails.Message)" -ForegroundColor Red
        }
        return $false
    }
}

# ==========================================
# 1. HEALTH CHECK TESTS
# ==========================================
Write-Host "`n=== HEALTH CHECK TESTS ===" -ForegroundColor Cyan

Test-Endpoint -Name "Health Check (Main Backend)" `
    -Url "$baseUrl/health"

Test-Endpoint -Name "Root Endpoint" `
    -Url "$baseUrl/"

Test-Endpoint -Name "Webhook Test Endpoint" `
    -Url "$baseUrl/api/webhooks/test"

# ==========================================
# 2. PAYMENT METHOD TESTS (Info Only)
# ==========================================
Write-Host "`n`n=== PAYMENT METHOD INFO TESTS ===" -ForegroundColor Cyan

Test-Endpoint -Name "Get Available Payment Methods" `
    -Url "$baseUrl/api/payments/methods"

# ==========================================
# 3. E-WALLET PAYMENT TESTS
# ==========================================
Write-Host "`n`n=== E-WALLET PAYMENT TESTS ===" -ForegroundColor Cyan

# Test GCash Payment Creation
$gcashPayload = @{
    amount = 100
    orderId = "test_gcash_$(Get-Date -Format 'yyyyMMddHHmmss')"
    customerName = "Test User"
    customerEmail = "test@xicar.com"
    customerPhone = "+639123456789"
    ewalletType = "GCASH"
    description = "Test GCash Payment"
    userId = "test_user_123"
}

Test-Endpoint -Name "Create GCash Payment" `
    -Url "$baseUrl/api/payments/create-ewallet-payment" `
    -Method "POST" `
    -Body $gcashPayload

# Test Maya Payment Creation
$mayaPayload = @{
    amount = 100
    orderId = "test_maya_$(Get-Date -Format 'yyyyMMddHHmmss')"
    customerName = "Test User"
    customerEmail = "test@xicar.com"
    customerPhone = "+639123456789"
    ewalletType = "PAYMAYA"
    description = "Test Maya Payment"
    userId = "test_user_123"
}

Test-Endpoint -Name "Create Maya Payment" `
    -Url "$baseUrl/api/payments/create-ewallet-payment" `
    -Method "POST" `
    -Body $mayaPayload

# ==========================================
# 4. QR PAYMENT TESTS
# ==========================================
Write-Host "`n`n=== QR PAYMENT TESTS ===" -ForegroundColor Cyan

$qrPayload = @{
    amount = 100
    orderId = "test_qr_$(Get-Date -Format 'yyyyMMddHHmmss')"
    description = "Test QR Payment"
    userId = "test_user_123"
}

Test-Endpoint -Name "Create QRPH Payment" `
    -Url "$baseUrl/api/payments/create-qr-payment" `
    -Method "POST" `
    -Body $qrPayload

# ==========================================
# 5. INVOICE PAYMENT TESTS (Credit Card)
# ==========================================
Write-Host "`n`n=== INVOICE PAYMENT TESTS ===" -ForegroundColor Cyan

$invoicePayload = @{
    amount = 100
    orderId = "test_invoice_$(Get-Date -Format 'yyyyMMddHHmmss')"
    customerName = "Test User"
    customerEmail = "test@xicar.com"
    customerPhone = "+639123456789"
    description = "Test Invoice Payment"
}

Test-Endpoint -Name "Create Payment Invoice" `
    -Url "$backendUrl/api/payments/create-payment" `
    -Method "POST" `
    -Body $invoicePayload

# ==========================================
# 6. VALIDATION TESTS (Should Fail)
# ==========================================
Write-Host "`n`n=== VALIDATION TESTS (Expected to Fail) ===" -ForegroundColor Cyan

# Test missing required fields
$invalidPayload = @{
    amount = 100
}

Write-Host "`n[TEST] Invalid E-Wallet Payment (Missing Fields)" -ForegroundColor Yellow
try {
    Invoke-RestMethod -Uri "$baseUrl/api/payments/create-ewallet-payment" `
        -Method "POST" `
        -Body ($invalidPayload | ConvertTo-Json) `
        -ContentType "application/json" `
        -ErrorAction Stop
    Write-Host "❌ Should have failed but passed" -ForegroundColor Red
}
catch {
    Write-Host "✅ Correctly rejected invalid request" -ForegroundColor Green
    Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Gray
}

# Test invalid e-wallet type
$invalidEwalletPayload = @{
    amount = 100
    orderId = "test_invalid"
    ewalletType = "INVALID_WALLET"
}

Write-Host "`n[TEST] Invalid E-Wallet Type" -ForegroundColor Yellow
try {
    Invoke-RestMethod -Uri "$baseUrl/api/payments/create-ewallet-payment" `
        -Method "POST" `
        -Body ($invalidEwalletPayload | ConvertTo-Json) `
        -ContentType "application/json" `
        -ErrorAction Stop
    Write-Host "❌ Should have failed but passed" -ForegroundColor Red
}
catch {
    Write-Host "✅ Correctly rejected invalid e-wallet type" -ForegroundColor Green
    Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Gray
}

# ==========================================
# SUMMARY
# ==========================================
Write-Host "`n`n========================================" -ForegroundColor Cyan
Write-Host "  TEST SUMMARY" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "Total Tests: $totalTests" -ForegroundColor White
Write-Host "Passed: $passedTests" -ForegroundColor Green
Write-Host "Failed: $($totalTests - $passedTests)" -ForegroundColor Red

if ($passedTests -eq $totalTests) {
    Write-Host "`n✅ ALL TESTS PASSED! Backend is working perfectly!" -ForegroundColor Green
} elseif ($passedTests -gt 0) {
    Write-Host "`n⚠️ SOME TESTS FAILED. Check errors above." -ForegroundColor Yellow
} else {
    Write-Host "`n❌ ALL TESTS FAILED. Backend may be down." -ForegroundColor Red
}

Write-Host "`n========================================`n" -ForegroundColor Cyan
