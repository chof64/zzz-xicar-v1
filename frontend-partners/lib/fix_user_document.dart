import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

Future<void> fixUserDocument() async {
  try {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return;
    }

    
    // Copy data from old document to new document with correct UID
    DocumentSnapshot oldDoc = await FirebaseFirestore.instance
        .collection('riders')
        .doc('naRYa6k5pZYYDwExKRFkaGH3mKN2')
        .get();

    if (oldDoc.exists) {
      Map<String, dynamic> userData = oldDoc.data() as Map<String, dynamic>;
      
      // Update the UID to match Firebase Auth
      userData['uid'] = user.uid;
      
      // Create new document with correct UID
      await FirebaseFirestore.instance
          .collection('riders')
          .doc(user.uid)
          .set(userData);
          
      
      // Optionally delete old document (commented out for safety)
      // await FirebaseFirestore.instance
      //     .collection('riders')
      //     .doc('naRYa6k5pZYYDwExKRFkaGH3mKN2')
      //     .delete();
      
    } else {
    }
    
  } catch (e) {
  }
}