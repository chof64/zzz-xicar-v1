# EmailJS Template Setup Guide

## Template Configuration

**Template ID**: `template_lnoypuu`  
**Service ID**: `pO3dXas88DMPJKKyh`  
**Public Key**: `FCeycz94EMFRZuAgGKEAf`

---

## Template Variables Reference

Based on your email image, your EmailJS template should use these variables:

### Header Section
```html
<div style="background: linear-gradient(135deg, #4ade80 0%, #22c55e 100%); padding: 40px; text-align: center;">
  <div style="background: white; display: inline-block; padding: 20px; border-radius: 12px;">
    <h1 style="color: #22c55e; margin: 0;">XICAR</h1>
  </div>
  <p style="color: white; margin-top: 20px;">Total Fare: ₱{{total_fare}}</p>
  <p style="color: white; font-size: 14px;">{{booking_date}}</p>
</div>
```

### Thank You Section
```html
<div style="padding: 30px; background: white;">
  <h2 style="color: #1f2937;">Thanks for riding, {{user_name}}</h2>
  <p style="color: #6b7280;">We hope you enjoyed your ride.</p>
  
  <!-- Car Image -->
  <div style="text-align: center; margin: 20px 0;">
    <img src="YOUR_CAR_IMAGE_URL" alt="Vehicle" style="max-width: 300px;">
  </div>
</div>
```

### Location Details
```html
<div style="padding: 20px; background: #f9fafb;">
  <h3 style="color: #1f2937;">Pick up location:</h3>
  <p style="color: #22c55e; margin: 5px 0;">📍 {{pickup_time}}</p>
  <a href="https://www.google.com/maps/search/?api=1&query={{pickup_location}}" 
     style="color: #3b82f6; text-decoration: none;">
    {{pickup_location}}
  </a>
  
  <h3 style="color: #1f2937; margin-top: 20px;">Final destination:</h3>
  <p style="color: #ef4444; margin: 5px 0;">📍 {{destination_time}}</p>
  <a href="https://www.google.com/maps/search/?api=1&query={{destination_location}}" 
     style="color: #3b82f6; text-decoration: none;">
    {{destination_location}}
  </a>
  
  <!-- Map Image (optional) -->
  <div style="margin-top: 20px; text-align: center;">
    <img src="MAP_SNAPSHOT_URL" alt="Route Map" style="width: 100%; max-width: 500px;">
  </div>
</div>
```

### Bill Details
```html
<div style="padding: 20px; background: white;">
  <h2 style="text-align: center; color: #1f2937; border-bottom: 2px solid #e5e7eb; padding-bottom: 10px;">
    Bill Details
  </h2>
  
  <table style="width: 100%; margin-top: 20px;">
    <tr>
      <td style="padding: 10px 0; color: #6b7280;">Base Fare</td>
      <td style="text-align: right; color: #1f2937;">PHP {{base_fare}}</td>
    </tr>
    <tr>
      <td style="padding: 10px 0; color: #6b7280;">Distance Charges</td>
      <td style="text-align: right; color: #1f2937;">PHP {{distance_charges}}</td>
    </tr>
    <tr>
      <td style="padding: 10px 0; color: #6b7280;">Time Charges</td>
      <td style="text-align: right; color: #1f2937;">PHP {{time_charges}}</td>
    </tr>
    <tr>
      <td style="padding: 10px 0; color: #6b7280;">Booking Fee</td>
      <td style="text-align: right; color: #1f2937;">PHP {{booking_fee}}</td>
    </tr>
    <tr>
      <td style="padding: 10px 0; color: #6b7280;">Tip</td>
      <td style="text-align: right; color: #1f2937;">PHP {{tip}}</td>
    </tr>
    <tr style="border-top: 2px solid #e5e7eb;">
      <td style="padding: 15px 0; color: #1f2937; font-weight: bold; font-size: 18px;">Total</td>
      <td style="text-align: right; color: #1f2937; font-weight: bold; font-size: 18px;">PHP {{total}}</td>
    </tr>
  </table>
</div>
```

### Payment Details
```html
<div style="padding: 20px; background: #f9fafb;">
  <h2 style="text-align: center; color: #1f2937; border-bottom: 2px solid #e5e7eb; padding-bottom: 10px;">
    Payment Details
  </h2>
  
  <table style="width: 100%; margin-top: 20px;">
    <tr>
      <td style="padding: 10px 0; color: #6b7280;">Paid By {{payment_method}}</td>
      <td style="text-align: right; color: #1f2937; font-weight: bold;">PHP {{paid_amount}}</td>
    </tr>
  </table>
</div>
```

### Driver Details
```html
<div style="padding: 20px; background: white;">
  <h3 style="color: #1f2937; margin-bottom: 15px;">You ride with</h3>
  
  <div style="display: flex; align-items: center; gap: 15px;">
    <!-- Driver Photo -->
    <div style="width: 80px; height: 80px; border-radius: 8px; overflow: hidden; background: #e5e7eb;">
      <img src="DRIVER_PHOTO_URL" alt="Driver" style="width: 100%; height: 100%; object-fit: cover;">
    </div>
    
    <div>
      <p style="margin: 5px 0; color: #1f2937; font-weight: bold;">Ride Id {{driver_id}}</p>
      <p style="margin: 5px 0; color: #1f2937;">{{driver_name}} (Rating {{driver_rating}} ⭐)</p>
      <p style="margin: 5px 0; color: #6b7280;">Vehicle Reg. No. {{vehicle_reg}}</p>
    </div>
  </div>
</div>
```

### Footer
```html
<div style="padding: 20px; background: #1f2937; text-align: center;">
  <p style="color: white; margin: 10px 0;">Get the Apps:</p>
  <!-- App Store Badges -->
  <div style="display: flex; justify-content: center; gap: 10px; margin-top: 15px;">
    <a href="YOUR_APP_STORE_LINK">
      <img src="APP_STORE_BADGE_URL" alt="App Store" style="height: 40px;">
    </a>
    <a href="YOUR_PLAY_STORE_LINK">
      <img src="PLAY_STORE_BADGE_URL" alt="Google Play" style="height: 40px;">
    </a>
  </div>
  
  <p style="color: #9ca3af; font-size: 12px; margin-top: 20px;">
    Booking ID: {{booking_id}}
  </p>
  <p style="color: #9ca3af; font-size: 12px;">
    © 2025 Xicar. All rights reserved.
  </p>
</div>
```

---

## Complete EmailJS Template

Here's a full template you can copy-paste into EmailJS:

```html
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Ride Invoice</title>
</head>
<body style="margin: 0; padding: 0; font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, 'Helvetica Neue', Arial, sans-serif;">
  <div style="max-width: 600px; margin: 0 auto; background: white;">
    
    <!-- Header -->
    <div style="background: linear-gradient(135deg, #4ade80 0%, #22c55e 100%); padding: 40px; text-align: center;">
      <div style="background: white; display: inline-block; padding: 20px; border-radius: 12px; margin-bottom: 15px;">
        <h1 style="color: #22c55e; margin: 0; font-size: 32px;">XICAR</h1>
      </div>
      <p style="color: white; margin: 10px 0; font-size: 18px; font-weight: bold;">Total Fare: ₱{{total_fare}}</p>
      <p style="color: rgba(255,255,255,0.9); font-size: 14px; margin: 5px 0;">{{booking_date}}</p>
    </div>
    
    <!-- Thank You -->
    <div style="padding: 30px; background: white; text-align: center;">
      <h2 style="color: #1f2937; font-size: 28px; margin: 0 0 10px 0;">Thanks for riding, {{user_name}}</h2>
      <p style="color: #6b7280; font-size: 16px;">We hope you enjoyed your ride.</p>
    </div>
    
    <!-- Locations -->
    <div style="padding: 20px 30px; background: #f9fafb;">
      <div style="margin-bottom: 25px;">
        <h3 style="color: #1f2937; font-size: 16px; margin: 0 0 8px 0;">Pick up location:</h3>
        <p style="color: #22c55e; margin: 0 0 5px 0; font-size: 14px;">📍 {{pickup_time}}</p>
        <a href="https://www.google.com/maps/search/?api=1&query={{pickup_location}}" 
           style="color: #3b82f6; text-decoration: none; font-size: 14px; word-break: break-word;">
          {{pickup_location}}
        </a>
      </div>
      
      <div>
        <h3 style="color: #1f2937; font-size: 16px; margin: 0 0 8px 0;">Final destination:</h3>
        <p style="color: #ef4444; margin: 0 0 5px 0; font-size: 14px;">📍 {{destination_time}}</p>
        <a href="https://www.google.com/maps/search/?api=1&query={{destination_location}}" 
           style="color: #3b82f6; text-decoration: none; font-size: 14px; word-break: break-word;">
          {{destination_location}}
        </a>
      </div>
    </div>
    
    <!-- Bill Details -->
    <div style="padding: 30px; background: white;">
      <h2 style="text-align: center; color: #1f2937; border-bottom: 2px solid #e5e7eb; padding-bottom: 15px; margin: 0 0 20px 0; font-size: 24px;">
        Bill Details
      </h2>
      
      <table style="width: 100%; border-collapse: collapse;">
        <tr>
          <td style="padding: 12px 0; color: #6b7280; font-size: 15px;">Base Fare</td>
          <td style="text-align: right; color: #1f2937; font-size: 15px;">PHP {{base_fare}}</td>
        </tr>
        <tr>
          <td style="padding: 12px 0; color: #6b7280; font-size: 15px;">Distance Charges</td>
          <td style="text-align: right; color: #1f2937; font-size: 15px;">PHP {{distance_charges}}</td>
        </tr>
        <tr>
          <td style="padding: 12px 0; color: #6b7280; font-size: 15px;">Time Charges</td>
          <td style="text-align: right; color: #1f2937; font-size: 15px;">PHP {{time_charges}}</td>
        </tr>
        <tr>
          <td style="padding: 12px 0; color: #6b7280; font-size: 15px;">Booking Fee</td>
          <td style="text-align: right; color: #1f2937; font-size: 15px;">PHP {{booking_fee}}</td>
        </tr>
        <tr>
          <td style="padding: 12px 0; color: #6b7280; font-size: 15px;">Tip</td>
          <td style="text-align: right; color: #1f2937; font-size: 15px;">PHP {{tip}}</td>
        </tr>
        <tr style="border-top: 2px solid #e5e7eb;">
          <td style="padding: 18px 0; color: #1f2937; font-weight: bold; font-size: 18px;">Total</td>
          <td style="text-align: right; color: #1f2937; font-weight: bold; font-size: 18px;">PHP {{total}}</td>
        </tr>
      </table>
    </div>
    
    <!-- Payment Details -->
    <div style="padding: 30px; background: #f9fafb;">
      <h2 style="text-align: center; color: #1f2937; border-bottom: 2px solid #e5e7eb; padding-bottom: 15px; margin: 0 0 20px 0; font-size: 24px;">
        Payment Details
      </h2>
      
      <table style="width: 100%; border-collapse: collapse;">
        <tr>
          <td style="padding: 12px 0; color: #6b7280; font-size: 15px;">Paid By {{payment_method}}</td>
          <td style="text-align: right; color: #1f2937; font-weight: bold; font-size: 16px;">PHP {{paid_amount}}</td>
        </tr>
      </table>
    </div>
    
    <!-- Driver Info -->
    <div style="padding: 30px; background: white;">
      <h3 style="color: #1f2937; margin: 0 0 20px 0; font-size: 18px;">You ride with</h3>
      
      <div style="background: #f9fafb; padding: 20px; border-radius: 12px;">
        <p style="margin: 8px 0; color: #1f2937; font-size: 15px;"><strong>Ride Id:</strong> {{driver_id}}</p>
        <p style="margin: 8px 0; color: #1f2937; font-size: 15px;"><strong>Driver:</strong> {{driver_name}} (Rating {{driver_rating}} ⭐)</p>
        <p style="margin: 8px 0; color: #6b7280; font-size: 14px;"><strong>Vehicle Reg. No.:</strong> {{vehicle_reg}}</p>
      </div>
    </div>
    
    <!-- Footer -->
    <div style="padding: 30px; background: #1f2937; text-align: center;">
      <p style="color: white; margin: 0 0 15px 0; font-size: 14px;">Get the Apps:</p>
      
      <p style="color: #9ca3af; font-size: 12px; margin: 25px 0 5px 0;">Booking ID: {{booking_id}}</p>
      <p style="color: #9ca3af; font-size: 12px; margin: 5px 0;">© 2025 Xicar. All rights reserved.</p>
      <p style="color: #9ca3af; font-size: 11px; margin: 15px 0 0 0;">
        This is an automated email. Please do not reply to this message.
      </p>
    </div>
    
  </div>
</body>
</html>
```

---

## How to Set Up in EmailJS

1. **Log in to EmailJS Dashboard**: https://dashboard.emailjs.com/

2. **Go to Email Templates**

3. **Edit Template**: `template_lnoypuu`

4. **Paste the HTML above** in the Content section

5. **Configure Email Settings**:
   - **Subject**: `🚗 Xicar Ride Invoice - {{booking_id}}`
   - **From Name**: `Xicar`
   - **Reply To**: Your support email

6. **Test the Template**:
   - Use the "Test" button
   - Fill in sample data for all variables
   - Send test email to yourself

7. **Save the Template**

---

## Testing the Integration

After deployment, test with a completed ride:

```bash
# Check Cloud Function logs
firebase functions:log --only notifyUserRideCompleted

# Look for:
# - "Sending email to: user@example.com"
# - "Email sent successfully"
# - Status codes and responses
```

---

**Status**: ✅ Template ready to use  
**Integration**: ✅ Cloud Function deployed  
**Ready for**: Production testing

