# Backend Market Integration

This document describes the backend API endpoint required for Ghost Chat marketplace functionality.

## Status

⚠️ **PENDING IMPLEMENTATION** - The client-side code is complete and ready, but the backend endpoint does not exist yet.

## Required Endpoint

### POST /api/payment/market-purchase

Creates a payment session for purchasing marketplace items through İyzico payment gateway.

#### Request Headers

```
Authorization: Bearer <firebase-jwt-token>
Content-Type: application/json
```

#### Request Body

```json
{
  "itemId": "string",      // Market item ID from MarketItemModel
  "userId": "string",      // Firebase UID of purchasing user
  "itemName": "string",    // Display name of the item
  "price": "number",       // Price in TRY (Turkish Lira)
  "userEmail": "string",   // User's email for İyzico
  "userName": "string"     // User's display name
}
```

#### Success Response (200 OK)

```json
{
  "success": true,
  "checkoutFormUrl": "https://sandbox-payment.iyzipay.com/...",
  "conversationId": "string",   // Optional: tracking ID
  "paymentId": "string"         // Optional: İyzico payment ID
}
```

#### Error Response (400/500)

```json
{
  "success": false,
  "error": "Error message description"
}
```

## Implementation Requirements

### 1. İyzico Integration

Follow the existing pattern used in `/api/payment/create-payment` endpoint:

1. Initialize İyzico client with API credentials
2. Create checkout form request with:
   - Price and basket items
   - Buyer information (userId, email, name)
   - Callback URLs for success/failure
3. Return checkout form URL to client

### 2. Firestore Write on Success

After İyzico payment confirmation (via webhook), write to Firestore:

**Collection**: `users/{userId}/inventory`

**Document Structure**:
```json
{
  "itemId": "string",
  "itemType": "string",        // MarketItemType enum value
  "purchasedAt": "timestamp",
  "equipped": false,           // Default to false
  "paymentId": "string",       // İyzico payment ID
  "price": number,
  "currency": "TRY"
}
```

### 3. Webhook Handling

İyzico will send a webhook notification on payment completion. The webhook handler should:

1. Verify webhook signature
2. Check payment status (success/failure)
3. Write to Firestore inventory if successful
4. Update payment record status

### 4. Security Considerations

- **Authentication**: Verify Firebase JWT token in Authorization header
- **Authorization**: Ensure userId in request matches the authenticated user's UID
- **Input Validation**: 
  - Validate itemId exists in marketplace
  - Verify price matches the item's actual price (prevent client-side price manipulation)
  - Sanitize all string inputs
- **Rate Limiting**: Prevent abuse with per-user purchase rate limits
- **Idempotency**: Use conversation/request ID to prevent duplicate purchases

### 5. Error Handling

Return appropriate HTTP status codes:

- `400 Bad Request`: Invalid input, price mismatch, item not found
- `401 Unauthorized`: Missing or invalid JWT token
- `403 Forbidden`: User attempting to purchase for different userId
- `409 Conflict`: User already owns this item
- `500 Internal Server Error`: İyzico API failure, database error

## Testing

### Test Scenarios

1. **Happy Path**: Valid item purchase with correct price
2. **Price Manipulation**: Client sends lower price than actual
3. **Duplicate Purchase**: User already owns the item
4. **Invalid Item**: Non-existent itemId
5. **Authentication Failure**: Missing or invalid JWT
6. **İyzico Failure**: Payment gateway timeout/error

### Test Data

Use sandbox İyzico credentials for testing. Test marketplace items:

```json
{
  "itemId": "bg_abstract_001",
  "itemName": "Soyut Uzay",
  "price": 50,
  "type": "profileBackground"
}
```

## Client-Side Implementation

The client is already implemented and waiting for this endpoint:

**File**: `lib/core/services/payment_service.dart:153`

```dart
static Future<bool> purchaseMarketItem({
  required String userId,
  required String userEmail,
  required String userName,
  required String itemId,
  required String itemName,
  required double price,
}) async {
  // Makes POST request to /api/payment/market-purchase
  // Opens returned checkoutFormUrl in external browser
  // Returns true on success
}
```

**Usage**: Called by `MarketService.purchasePaidItem()` when user clicks "Satın Al" button on paid items.

## Free Items (No Payment Required)

Free items (country flags) do **NOT** use this endpoint. They are granted via `MarketService.purchaseFreeItem()` which writes directly to Firestore without payment processing.

## Related Files

- Client payment service: `lib/core/services/payment_service.dart`
- Market service: `lib/core/services/market_service.dart`
- Item models: `lib/core/models/market_item_model.dart`
- Existing payment endpoint: `/api/payment/create-payment` (reference implementation)

## Next Steps

1. ✅ Client-side implementation complete
2. ⏳ Backend endpoint implementation (this document)
3. ⏳ İyzico webhook handler
4. ⏳ Firestore security rules update
5. ⏳ End-to-end testing with sandbox İyzico
6. ⏳ Production deployment with production İyzico credentials
