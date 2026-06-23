#!/usr/bin/env python3
"""Restructure the confirm modal: comment out old code, insert confirm logic into new design."""

with open('lib/main.dart', 'r') as f:
    lines = f.readlines()

# Find the new onPressed line (height: 54 is unique to new code)
new_onpressed_line = None
for i, line in enumerate(lines):
    if 'height: 54,' in line:
        for j in range(i+1, min(i+5, len(lines))):
            if 'onPressed: isLoading ? null : () async {' in lines[j]:
                new_onpressed_line = j
                break
        if new_onpressed_line:
            break

# Find old confirm button onPressed (height: 50)
old_onpressed_line = None
for i in range(new_onpressed_line+1, len(lines)):
    if 'height: 50,' in lines[i]:
        for j in range(i+1, min(i+5, len(lines))):
            if 'onPressed: isLoading ? null : () async {' in lines[j]:
                old_onpressed_line = j
                break
        if old_onpressed_line:
            break

# Find old onPressed closing brace
old_onpressed_end = None
for i in range(old_onpressed_line+1, len(lines)):
    stripped = lines[i].strip()
    if stripped == '},':
        # Check if next non-empty line has 'style: ElevatedButton'
        for k in range(i+1, min(i+3, len(lines))):
            if 'style: ElevatedButton' in lines[k]:
                old_onpressed_end = i
                break
        if old_onpressed_end:
            break

# Find the _handleOnlinePayment line
handle_payment_line = None
for i in range(old_onpressed_end, len(lines)):
    if '// Handle online payment for booking' in lines[i]:
        handle_payment_line = i
        break

print(f'new_onpressed_line (0-idx): {new_onpressed_line} (file line {new_onpressed_line + 1})')
print(f'old_onpressed_line (0-idx): {old_onpressed_line} (file line {old_onpressed_line + 1})')
print(f'old_onpressed_end  (0-idx): {old_onpressed_end} (file line {old_onpressed_end + 1})')
print(f'handle_payment_line(0-idx): {handle_payment_line} (file line {handle_payment_line + 1})')

# Extract the onPressed body (the logic we want to keep)
onpressed_body_lines = lines[old_onpressed_line+1:old_onpressed_end]
print(f'onPressed body: {len(onpressed_body_lines)} lines')

# Lines to comment out: from new_onpressed_line+1 (orphaned old UI) 
# through handle_payment_line-1 (right before _handleOnlinePayment comment)
comment_start = new_onpressed_line + 1  # first orphaned old code line
comment_end = handle_payment_line  # exclusive; this line stays

print(f'Will comment out lines {comment_start+1} to {comment_end} (file lines)')
print(f'That is {comment_end - comment_start} lines of old code')

# Build the new section that replaces lines[comment_start:comment_end]
new_section = []

# 1. The confirm button onPressed body (preserved from old code)
for line in onpressed_body_lines:
    new_section.append(line)

# 2. Close the onPressed callback
new_section.append('                            },\n')

# 3. New modern button styling
new_section.append('                            style: ElevatedButton.styleFrom(\n')
new_section.append('                              backgroundColor: ThemeService.c600,\n')
new_section.append('                              foregroundColor: Colors.white,\n')
new_section.append('                              shape: RoundedRectangleBorder(\n')
new_section.append('                                borderRadius: BorderRadius.circular(16),\n')
new_section.append('                              ),\n')
new_section.append('                              elevation: 2,\n')
new_section.append('                              shadowColor: ThemeService.c600.withValues(alpha: 0.3),\n')
new_section.append('                            ),\n')

# 4. New modern button child
new_section.append('                            child: isLoading\n')
new_section.append('                                ? Row(\n')
new_section.append('                                    mainAxisSize: MainAxisSize.min,\n')
new_section.append('                                    children: [\n')
new_section.append('                                      SizedBox(\n')
new_section.append('                                        height: 20,\n')
new_section.append('                                        width: 20,\n')
new_section.append('                                        child: CircularProgressIndicator(\n')
new_section.append('                                          color: Colors.white,\n')
new_section.append('                                          strokeWidth: 2.5,\n')
new_section.append('                                        ),\n')
new_section.append('                                      ),\n')
new_section.append('                                      SizedBox(width: 10),\n')
new_section.append("                                      Text(\n")
new_section.append("                                        isProcessingOnlinePayment ? 'Processing Payment...' : 'Creating Booking...',\n")
new_section.append('                                        style: TextStyle(\n')
new_section.append('                                          fontSize: 15,\n')
new_section.append('                                          fontWeight: FontWeight.w600,\n')
new_section.append('                                          color: Colors.white,\n')
new_section.append('                                        ),\n')
new_section.append('                                      ),\n')
new_section.append('                                    ],\n')
new_section.append('                                  )\n')
new_section.append('                                : Row(\n')
new_section.append('                                    mainAxisAlignment: MainAxisAlignment.center,\n')
new_section.append('                                    children: [\n')
new_section.append('                                      Icon(Icons.check_circle_outline_rounded, size: 20),\n')
new_section.append('                                      SizedBox(width: 8),\n')
new_section.append("                                      Text(\n")
new_section.append("                                        'Confirm & Book Ride',\n")
new_section.append('                                        style: TextStyle(\n')
new_section.append('                                          fontSize: 16,\n')
new_section.append('                                          fontWeight: FontWeight.w700,\n')
new_section.append('                                          letterSpacing: -0.3,\n')
new_section.append('                                        ),\n')
new_section.append('                                      ),\n')
new_section.append('                                    ],\n')
new_section.append('                                  ),\n')
new_section.append('                          ),\n')
new_section.append('                        ),\n')
new_section.append('\n')

# 5. Cancel button
new_section.append('                        SizedBox(height: 8),\n')
new_section.append('                        Center(\n')
new_section.append('                          child: TextButton(\n')
new_section.append('                            onPressed: isLoading ? null : () => Navigator.pop(context),\n')
new_section.append("                            child: Text('Cancel', style: TextStyle(fontSize: 13, color: Colors.grey[500], fontWeight: FontWeight.w500)),\n")
new_section.append('                          ),\n')
new_section.append('                        ),\n')
new_section.append('\n')
new_section.append('                        SizedBox(height: 8),\n')

# 6. Close the widget tree
new_section.append('                      ],\n')    # Column children
new_section.append('                    ),\n')       # Padding child
new_section.append('                  ),\n')         # Padding
new_section.append('                ],\n')           # outer Column children
new_section.append('              ),\n')             # outer Column
new_section.append('            ),\n')               # SingleChildScrollView child Padding
new_section.append('          ),\n')                 # SingleChildScrollView
new_section.append('        );\n')                   # Container
new_section.append('        // ═══════════════════════════════════════════════════════════\n')
new_section.append('        // ══════════ NEW MODERN REDESIGN — END ════════════════════\n')
new_section.append('        // ═══════════════════════════════════════════════════════════\n')
new_section.append('\n')

# 7. Comment out the old code
new_section.append('        /* ═══════════════════════════════════════════════════════════\n')
new_section.append('         * ══════════ OLD CONFIRM MODAL UI — COMMENTED OUT ══════════\n')
new_section.append('         * ═══════════════════════════════════════════════════════════\n')

# Add old code as comments
old_code_lines = lines[comment_start:comment_end]
for line in old_code_lines:
    # Don't nest comments - escape any */ in old code
    escaped = line.replace('*/', '* /')
    new_section.append(escaped)

new_section.append('         * ═══════════════════════════════════════════════════════════\n')
new_section.append('         * ══════════ END OLD CONFIRM MODAL UI ══════════════════════\n')
new_section.append('         * ═══════════════════════════════════════════════════════════ */\n')
new_section.append('\n')

# 8. Close the function
new_section.append('      },\n')    # StatefulBuilder builder return
new_section.append('    );\n')      # StatefulBuilder
new_section.append('  }\n')         # _buildBookingConfirmationModal
new_section.append('\n')

# Assemble the final file
result = lines[:comment_start] + new_section + lines[comment_end:]

# But wait - we need to also not have the old closing brackets and StatefulBuilder.
# The old code in the comment block already includes those. And after handle_payment_line
# is _handleOnlinePayment which should still be there.
# But the old code's StatefulBuilder closing was part of the function, which is now
# replaced by our new closing brackets above.
# The handle_payment_line stays as-is since we used comment_end = handle_payment_line (exclusive).

with open('lib/main.dart', 'w') as f:
    f.writelines(result)

print(f'\nDone! Wrote {len(result)} lines (was {len(lines)} lines)')
print(f'Added {len(new_section)} lines of new content')
print(f'Commented out {len(old_code_lines)} lines of old code')
