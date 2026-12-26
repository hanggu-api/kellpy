// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Flowai';

  @override
  String get login => 'Login';

  @override
  String get register => 'Register';

  @override
  String get email => 'Email';

  @override
  String get phone => 'Phone';

  @override
  String get password => 'Password';

  @override
  String get confirmPassword => 'Confirm Password';

  @override
  String get name => 'Name';

  @override
  String get forgotPassword => 'Forgot Password?';

  @override
  String get loginButton => 'Log In';

  @override
  String get registerButton => 'Create Account';

  @override
  String get orContinueWith => 'Or continue with';

  @override
  String get google => 'Google';

  @override
  String get apple => 'Apple';

  @override
  String get dontHaveAccount => 'Don\'t have an account?';

  @override
  String get alreadyHaveAccount => 'Already have an account?';

  @override
  String get signUp => 'Sign Up';

  @override
  String get welcomeBack => 'Welcome back';

  @override
  String get createYourAccount => 'Create your account';

  @override
  String get enterYourDetails => 'Enter your details to get started';

  @override
  String get selectRole => 'Select your role';

  @override
  String get roleClient => 'Passenger';

  @override
  String get roleProvider => 'Driver';

  @override
  String get roleStoreOwner => 'Store Owner';

  @override
  String get roleDeliveryDriver => 'Delivery Driver';

  @override
  String get vehicleType => 'Vehicle Type';

  @override
  String get vehicleBrand => 'Brand';

  @override
  String get vehicleModel => 'Model';

  @override
  String get vehicleColor => 'Color';

  @override
  String get vehicleYear => 'Year';

  @override
  String get vehiclePlate => 'Plate';

  @override
  String get referralCode => 'Referral Code (optional)';

  @override
  String get home => 'Home';

  @override
  String get rides => 'Rides';

  @override
  String get wallet => 'Wallet';

  @override
  String get profile => 'Profile';

  @override
  String get settings => 'Settings';

  @override
  String get logout => 'Logout';

  @override
  String get requestRide => 'Request Ride';

  @override
  String get whereTo => 'Where to?';

  @override
  String get currentLocation => 'Current Location';

  @override
  String get selectDestination => 'Select Destination';

  @override
  String get requesting => 'Requesting...';

  @override
  String get findingDriver => 'Finding a driver...';

  @override
  String get driverFound => 'Driver found!';

  @override
  String get driverArriving => 'Driver is arriving';

  @override
  String get driverArrived => 'Driver has arrived';

  @override
  String get inTrip => 'In Trip';

  @override
  String get tripCompleted => 'Trip Completed';

  @override
  String get rateYourDriver => 'Rate your driver';

  @override
  String get payment => 'Payment';

  @override
  String get cash => 'Cash';

  @override
  String get card => 'Card';

  @override
  String get point => 'Point (Card Machine)';

  @override
  String get addCard => 'Add Card';

  @override
  String get selectPaymentMethod => 'Select Payment Method';

  @override
  String get fare => 'Fare';

  @override
  String get distance => 'Distance';

  @override
  String get duration => 'Duration';

  @override
  String get cancelRide => 'Cancel Ride';

  @override
  String get confirmCancel => 'Are you sure you want to cancel?';

  @override
  String get yesCancel => 'Yes, Cancel';

  @override
  String get noKeep => 'No, Keep Ride';

  @override
  String get rideCancelled => 'Ride Cancelled';

  @override
  String get passengerCancelledRideNoticeTitle =>
      'The passenger cancelled the ride';

  @override
  String passengerCancellationFeeNotice(String amount) {
    return 'You will receive $amount as a cancellation fee.';
  }

  @override
  String get passengerCancellationFeeLoading => 'Loading cancellation fee...';

  @override
  String get passengerCancellationDetailsError =>
      'Could not load the cancellation fee details.';

  @override
  String get passengerCancellationFreeUnderThreshold =>
      'Before 500 m: no cancellation fee.';

  @override
  String get cancellationPolicyLearnMore =>
      'Learn more about the cancellation policy';

  @override
  String get cancellationNoticeDismiss => 'Close';

  @override
  String get driverCancelled => 'Driver cancelled the ride';

  @override
  String get noDriversAvailable => 'No drivers available nearby';

  @override
  String get tryAgain => 'Try Again';

  @override
  String get destinationRequired => 'Please select a destination';

  @override
  String get loading => 'Loading...';

  @override
  String get error => 'Error';

  @override
  String get retry => 'Retry';

  @override
  String get save => 'Save';

  @override
  String get edit => 'Edit';

  @override
  String get delete => 'Delete';

  @override
  String get confirm => 'Confirm';

  @override
  String get cancel => 'Cancel';

  @override
  String get ok => 'OK';

  @override
  String get next => 'Next';

  @override
  String get back => 'Back';

  @override
  String get skip => 'Skip';

  @override
  String get done => 'Done';

  @override
  String get search => 'Search';

  @override
  String get filter => 'Filter';

  @override
  String get sort => 'Sort';

  @override
  String get clear => 'Clear';

  @override
  String get apply => 'Apply';

  @override
  String get language => 'Language';

  @override
  String get selectLanguage => 'Select Language';

  @override
  String get english => 'English';

  @override
  String get spanish => 'Spanish';

  @override
  String get french => 'French';

  @override
  String get portugueseBrazil => 'Portuguese (Brazil)';

  @override
  String get portuguesePortugal => 'Portuguese (Portugal)';

  @override
  String get notifications => 'Notifications';

  @override
  String get enableNotifications => 'Enable Notifications';

  @override
  String get pushNotifications => 'Push Notifications';

  @override
  String get emailNotifications => 'Email Notifications';

  @override
  String get smsNotifications => 'SMS Notifications';

  @override
  String get privacyPolicy => 'Privacy Policy';

  @override
  String get termsOfService => 'Terms of Service';

  @override
  String get about => 'About';

  @override
  String get version => 'Version';

  @override
  String get help => 'Help';

  @override
  String get support => 'Support';

  @override
  String get contactUs => 'Contact Us';

  @override
  String get inviteFriends => 'Invite Friends';

  @override
  String get referralCodeLabel => 'Your Referral Code';

  @override
  String get earnings => 'Earnings';

  @override
  String get todayEarnings => 'Today\'s Earnings';

  @override
  String get weekEarnings => 'This Week';

  @override
  String get monthEarnings => 'This Month';

  @override
  String get totalEarnings => 'Total Earnings';

  @override
  String get withdraw => 'Withdraw';

  @override
  String get bankAccount => 'Bank Account';

  @override
  String get addBankAccount => 'Add Bank Account';

  @override
  String get payoutHistory => 'Payout History';

  @override
  String get pending => 'Pending';

  @override
  String get completed => 'Completed';

  @override
  String get failed => 'Failed';

  @override
  String get processing => 'Processing';

  @override
  String get availableBalance => 'Available Balance';

  @override
  String get rideHistory => 'Ride History';

  @override
  String get upcomingRides => 'Upcoming Rides';

  @override
  String get pastRides => 'Past Rides';

  @override
  String get rideDetails => 'Ride Details';

  @override
  String get pickupLocation => 'Pickup Location';

  @override
  String get dropoffLocation => 'Drop-off Location';

  @override
  String get driverInfo => 'Driver Info';

  @override
  String get vehicleInfo => 'Vehicle Info';

  @override
  String get licensePlate => 'License Plate';

  @override
  String get driverName => 'Driver Name';

  @override
  String get driverRating => 'Driver Rating';

  @override
  String get yourRating => 'Your Rating';

  @override
  String get addTip => 'Add Tip';

  @override
  String get receipt => 'Receipt';

  @override
  String get downloadReceipt => 'Download Receipt';

  @override
  String get shareReceipt => 'Share Receipt';

  @override
  String get safety => 'Safety';

  @override
  String get emergencyButton => 'Emergency Button';

  @override
  String get shareTrip => 'Share Trip';

  @override
  String get trustedContacts => 'Trusted Contacts';

  @override
  String get addTrustedContact => 'Add Trusted Contact';

  @override
  String get verifyIdentity => 'Verify Identity';

  @override
  String get verificationPending => 'Verification Pending';

  @override
  String get verified => 'Verified';

  @override
  String get documents => 'Documents';

  @override
  String get uploadDocument => 'Upload Document';

  @override
  String get documentType => 'Document Type';

  @override
  String get cnh => 'Driver\'s License (CNH)';

  @override
  String get cpf => 'CPF';

  @override
  String get rg => 'RG';

  @override
  String get vehicleRegistration => 'Vehicle Registration (CRLV)';

  @override
  String get insurance => 'Insurance';

  @override
  String get profilePhoto => 'Profile Photo';

  @override
  String get takePhoto => 'Take Photo';

  @override
  String get chooseFromGallery => 'Choose from Gallery';

  @override
  String get removePhoto => 'Remove Photo';

  @override
  String get editProfile => 'Edit Profile';

  @override
  String get changePassword => 'Change Password';

  @override
  String get currentPassword => 'Current Password';

  @override
  String get newPassword => 'New Password';

  @override
  String get confirmNewPassword => 'Confirm New Password';

  @override
  String get passwordChanged => 'Password changed successfully';

  @override
  String get accountDeleted => 'Account deleted';

  @override
  String get deleteAccount => 'Delete Account';

  @override
  String get deleteAccountConfirm =>
      'Are you sure? This action cannot be undone.';

  @override
  String get offline => 'Offline';

  @override
  String get online => 'Online';

  @override
  String get goOnline => 'Go Online';

  @override
  String get goOffline => 'Go Offline';

  @override
  String get waitingForRide => 'Waiting for ride requests...';

  @override
  String get acceptRide => 'Accept Ride';

  @override
  String get declineRide => 'Decline Ride';

  @override
  String get rideRequest => 'Ride Request';

  @override
  String get passengerName => 'Passenger Name';

  @override
  String get passengerRating => 'Passenger Rating';

  @override
  String get estimatedFare => 'Estimated Fare';

  @override
  String get estimatedDistance => 'Estimated Distance';

  @override
  String get estimatedTime => 'Estimated Time';

  @override
  String get navigateToPickup => 'Navigate to Pickup';

  @override
  String get startTrip => 'Start Trip';

  @override
  String get arrivedAtPickup => 'Arrived at Pickup';

  @override
  String get endTrip => 'End Trip';

  @override
  String get tripSummary => 'Trip Summary';

  @override
  String get earningsBreakdown => 'Earnings Breakdown';

  @override
  String get baseFare => 'Base Fare';

  @override
  String get distanceFare => 'Distance Fare';

  @override
  String get timeFare => 'Time Fare';

  @override
  String get surgeFare => 'Surge Fare';

  @override
  String get platformFee => 'Platform Fee';

  @override
  String get yourEarnings => 'Your Earnings';

  @override
  String get cashCollected => 'Cash Collected';

  @override
  String get cardPayment => 'Card Payment';

  @override
  String get pointPayment => 'Point Payment';

  @override
  String get connectPoint => 'Connect Point';

  @override
  String get disconnectPoint => 'Disconnect Point';

  @override
  String get pointDevice => 'Point Device';

  @override
  String get selectPointDevice => 'Select Point Device';

  @override
  String get noPointDevice => 'No Point Device connected';

  @override
  String get pointConnected => 'Point Connected';

  @override
  String get pointDisconnected => 'Point Disconnected';

  @override
  String get chargePoint => 'Charge on Point';

  @override
  String get pointChargeAmount => 'Amount to Charge';

  @override
  String get pointChargeSuccess => 'Charge successful!';

  @override
  String get pointChargeFailed => 'Charge failed. Try again.';

  @override
  String get store => 'Store';

  @override
  String get myStore => 'My Store';

  @override
  String get createStore => 'Create Store';

  @override
  String get storeName => 'Store Name';

  @override
  String get storeDescription => 'Description';

  @override
  String get storeCategory => 'Category';

  @override
  String get storeAddress => 'Address';

  @override
  String get storePhone => 'Phone';

  @override
  String get storeWhatsApp => 'WhatsApp';

  @override
  String get storeHours => 'Opening Hours';

  @override
  String get storeDelivery => 'Delivery';

  @override
  String get storePickup => 'Pickup';

  @override
  String get storeBooking => 'Booking';

  @override
  String get products => 'Products';

  @override
  String get addProduct => 'Add Product';

  @override
  String get editProduct => 'Edit Product';

  @override
  String get productName => 'Product Name';

  @override
  String get productDescription => 'Description';

  @override
  String get productPrice => 'Price';

  @override
  String get productImage => 'Image';

  @override
  String get productCategory => 'Category';

  @override
  String get productOptions => 'Options';

  @override
  String get orders => 'Orders';

  @override
  String get newOrder => 'New Order';

  @override
  String get orderStatus => 'Order Status';

  @override
  String get orderDetails => 'Order Details';

  @override
  String get customer => 'Customer';

  @override
  String get items => 'Items';

  @override
  String get quantity => 'Quantity';

  @override
  String get subtotal => 'Subtotal';

  @override
  String get deliveryFee => 'Delivery Fee';

  @override
  String get total => 'Total';

  @override
  String get prepareOrder => 'Prepare Order';

  @override
  String get readyForPickup => 'Ready for Pickup';

  @override
  String get outForDelivery => 'Out for Delivery';

  @override
  String get delivered => 'Delivered';

  @override
  String get cancelOrder => 'Cancel Order';

  @override
  String get orderCancelled => 'Order Cancelled';

  @override
  String get appointments => 'Appointments';

  @override
  String get newAppointment => 'New Appointment';

  @override
  String get appointmentDetails => 'Appointment Details';

  @override
  String get service => 'Service';

  @override
  String get professional => 'Professional';

  @override
  String get date => 'Date';

  @override
  String get time => 'Time';

  @override
  String get book => 'Book';

  @override
  String get reschedule => 'Reschedule';

  @override
  String get cancelAppointment => 'Cancel Appointment';

  @override
  String get appointmentConfirmed => 'Appointment Confirmed';

  @override
  String get availability => 'Availability';

  @override
  String get setAvailability => 'Set Availability';

  @override
  String get resources => 'Resources';

  @override
  String get addResource => 'Add Resource';

  @override
  String get resourceName => 'Resource Name';

  @override
  String get resourceType => 'Type';

  @override
  String get resourceCapacity => 'Capacity';

  @override
  String get members => 'Team Members';

  @override
  String get inviteMember => 'Invite Member';

  @override
  String get memberRole => 'Role';

  @override
  String get owner => 'Owner';

  @override
  String get manager => 'Manager';

  @override
  String get staff => 'Staff';

  @override
  String get delivery => 'Delivery';

  @override
  String get removeMember => 'Remove Member';

  @override
  String get analytics => 'Analytics';

  @override
  String get revenue => 'Revenue';

  @override
  String get ordersCount => 'Orders';

  @override
  String get customers => 'Customers';

  @override
  String get rating => 'Rating';

  @override
  String get reviews => 'Reviews';

  @override
  String get writeReview => 'Write Review';

  @override
  String get yourReview => 'Your Review';

  @override
  String get submitReview => 'Submit Review';

  @override
  String get thankYouForReview => 'Thank you for your review!';

  @override
  String get chat => 'Chat';

  @override
  String get messages => 'Messages';

  @override
  String get sendMessage => 'Send Message';

  @override
  String get typeMessage => 'Type a message...';

  @override
  String get attachFile => 'Attach File';

  @override
  String get attachPhoto => 'Attach Photo';

  @override
  String get location => 'Location';

  @override
  String get sendLocation => 'Send Location';

  @override
  String get call => 'Call';

  @override
  String get videoCall => 'Video Call';

  @override
  String get blockUser => 'Block User';

  @override
  String get reportUser => 'Report User';

  @override
  String get accountSettings => 'Account Settings';

  @override
  String get notificationSettings => 'Notification Settings';

  @override
  String get privacySettings => 'Privacy Settings';

  @override
  String get securitySettings => 'Security Settings';

  @override
  String get appearanceSettings => 'Appearance Settings';

  @override
  String get theme => 'Theme';

  @override
  String get lightMode => 'Light Mode';

  @override
  String get darkMode => 'Dark Mode';

  @override
  String get systemDefault => 'System Default';

  @override
  String get fontSize => 'Font Size';

  @override
  String get small => 'Small';

  @override
  String get medium => 'Medium';

  @override
  String get large => 'Large';

  @override
  String get mapStyle => 'Map Style';

  @override
  String get standard => 'Standard';

  @override
  String get satellite => 'Satellite';

  @override
  String get hybrid => 'Hybrid';

  @override
  String get units => 'Units';

  @override
  String get metric => 'Metric (km)';

  @override
  String get imperial => 'Imperial (mi)';

  @override
  String get currency => 'Currency';

  @override
  String get brl => 'Brazilian Real (BRL)';

  @override
  String get usd => 'US Dollar (USD)';

  @override
  String get eur => 'Euro (EUR)';

  @override
  String get helpCenter => 'Help Center';

  @override
  String get faq => 'FAQ';

  @override
  String get contactSupport => 'Contact Support';

  @override
  String get liveChat => 'Live Chat';

  @override
  String get callSupport => 'Call Support';

  @override
  String get emailSupport => 'Email Support';

  @override
  String get feedback => 'Feedback';

  @override
  String get rateApp => 'Rate App';

  @override
  String get shareApp => 'Share App';

  @override
  String get aboutApp => 'About App';

  @override
  String get legal => 'Legal';

  @override
  String get licenses => 'Licenses';

  @override
  String get openSourceLicenses => 'Open Source Licenses';

  @override
  String get privacyPolicyLink => 'Privacy Policy';

  @override
  String get termsOfServiceLink => 'Terms of Service';

  @override
  String get cookiePolicy => 'Cookie Policy';

  @override
  String get dataDeletion => 'Data Deletion Request';

  @override
  String get exportData => 'Export My Data';

  @override
  String get accessibility => 'Accessibility';

  @override
  String get highContrast => 'High Contrast';

  @override
  String get screenReader => 'Screen Reader Support';

  @override
  String get reduceMotion => 'Reduce Motion';

  @override
  String get zoom => 'Zoom';

  @override
  String get searchPlaceholder => 'Search...';

  @override
  String get noResults => 'No results found';

  @override
  String get emptyState => 'Nothing here yet';

  @override
  String get pullToRefresh => 'Pull to refresh';

  @override
  String get swipeToRefresh => 'Swipe to refresh';

  @override
  String get loadingMore => 'Loading more...';

  @override
  String get endOfList => 'End of list';

  @override
  String get tryAgainLater => 'Try again later';

  @override
  String get somethingWentWrong => 'Something went wrong';

  @override
  String get checkConnection => 'Check your connection';

  @override
  String get permissionRequired => 'Permission required';

  @override
  String get grantPermission => 'Grant permission';

  @override
  String get locationPermission => 'Location permission needed';

  @override
  String get nativeDriverGpsSyncTitle => 'GPS sync';

  @override
  String get nativeDriverGpsSyncWaiting => 'Waiting for GPS';

  @override
  String get nativeDriverGpsSyncConfirmed => 'Confirmed and saved';

  @override
  String get nativeDriverGpsSyncReceivedNotPersisted => 'Received, not saved';

  @override
  String get nativeDriverGpsSyncNotConfirmed => 'Not confirmed';

  @override
  String get nativeDriverGpsSyncSent => 'Sent by GPS';

  @override
  String get nativeDriverGpsSyncBackendResponse => 'Backend response';

  @override
  String get nativeDriverGpsSyncNoPayload => 'Waiting for first GPS send';

  @override
  String get nativeDriverGpsSyncNoResponse => 'Waiting for backend response';

  @override
  String get clientLocationGpsSyncTitle => 'Client GPS';

  @override
  String get clientLocationGpsSyncExpand => 'Expand GPS details';

  @override
  String get clientLocationGpsSyncCollapse => 'Collapse GPS details';

  @override
  String get cameraPermission => 'Camera permission needed';

  @override
  String get storagePermission => 'Storage permission needed';

  @override
  String get notificationPermission => 'Notification permission needed';

  @override
  String get contactsPermission => 'Contacts permission needed';

  @override
  String get microphonePermission => 'Microphone permission needed';

  @override
  String get bluetoothPermission => 'Bluetooth permission needed';

  @override
  String get nearbyDevicesPermission => 'Nearby devices permission needed';

  @override
  String get backgroundLocationPermission =>
      'Background location needed for ride tracking';

  @override
  String get alwaysAllow => 'Always Allow';

  @override
  String get allowWhileUsing => 'Allow While Using';

  @override
  String get deny => 'Deny';

  @override
  String get openSettings => 'Open Settings';

  @override
  String permissionExplanation(Object permission) {
    return 'This app needs permission to $permission to work properly.';
  }

  @override
  String get updateAvailable => 'Update Available';

  @override
  String get newVersionAvailable =>
      'A new version is available. Please update.';

  @override
  String get updateNow => 'Update Now';

  @override
  String get later => 'Later';

  @override
  String get maintenanceMode => 'Maintenance Mode';

  @override
  String get appInMaintenance =>
      'The app is currently under maintenance. Please try again later.';

  @override
  String estimatedTimeBack(Object time) {
    return 'Estimated time back: $time';
  }

  @override
  String get forceUpdateRequired => 'Update Required';

  @override
  String get forceUpdateMessage =>
      'This version is no longer supported. Please update to continue.';

  @override
  String get biometricAuth => 'Biometric Authentication';

  @override
  String get enableBiometric => 'Enable Biometric Login';

  @override
  String get faceId => 'Face ID';

  @override
  String get touchId => 'Touch ID';

  @override
  String get fingerprint => 'Fingerprint';

  @override
  String get pinCode => 'PIN Code';

  @override
  String get setPinCode => 'Set PIN Code';

  @override
  String get enterPinCode => 'Enter PIN Code';

  @override
  String get confirmPinCode => 'Confirm PIN Code';

  @override
  String get pinCodeSet => 'PIN Code set successfully';

  @override
  String get incorrectPinCode => 'Incorrect PIN Code';

  @override
  String get tooManyAttempts => 'Too many attempts. Try again later.';

  @override
  String get forgotPinCode => 'Forgot PIN Code?';

  @override
  String get resetPinCode => 'Reset PIN Code';

  @override
  String get emergencyContacts => 'Emergency Contacts';

  @override
  String get addEmergencyContact => 'Add Emergency Contact';

  @override
  String get emergencyContactName => 'Name';

  @override
  String get emergencyContactPhone => 'Phone';

  @override
  String get emergencyContactRelationship => 'Relationship';

  @override
  String get sosActivated => 'SOS Activated';

  @override
  String get sosMessage =>
      'Emergency services and your contacts have been notified.';

  @override
  String get sosCancelled => 'SOS Cancelled';

  @override
  String get rideSharing => 'Ride Sharing';

  @override
  String get shareRideStatus => 'Share Ride Status';

  @override
  String get shareRideLink => 'Share Ride Link';

  @override
  String get stopSharing => 'Stop Sharing';

  @override
  String get liveLocation => 'Live Location';

  @override
  String get tracking => 'Tracking...';

  @override
  String arrivingIn(Object time) {
    return 'Arriving in $time';
  }

  @override
  String get minutes => 'minutes';

  @override
  String get seconds => 'seconds';

  @override
  String get hours => 'hours';

  @override
  String get days => 'days';

  @override
  String get weeks => 'weeks';

  @override
  String get months => 'months';

  @override
  String get years => 'years';

  @override
  String get today => 'Today';

  @override
  String get tomorrow => 'Tomorrow';

  @override
  String get yesterday => 'Yesterday';

  @override
  String get thisWeek => 'This Week';

  @override
  String get lastWeek => 'Last Week';

  @override
  String get thisMonth => 'This Month';

  @override
  String get lastMonth => 'Last Month';

  @override
  String get thisYear => 'This Year';

  @override
  String get lastYear => 'Last Year';

  @override
  String get january => 'January';

  @override
  String get february => 'February';

  @override
  String get march => 'March';

  @override
  String get april => 'April';

  @override
  String get may => 'May';

  @override
  String get june => 'June';

  @override
  String get july => 'July';

  @override
  String get august => 'August';

  @override
  String get september => 'September';

  @override
  String get october => 'October';

  @override
  String get november => 'November';

  @override
  String get december => 'December';

  @override
  String get monday => 'Monday';

  @override
  String get tuesday => 'Tuesday';

  @override
  String get wednesday => 'Wednesday';

  @override
  String get thursday => 'Thursday';

  @override
  String get friday => 'Friday';

  @override
  String get saturday => 'Saturday';

  @override
  String get sunday => 'Sunday';

  @override
  String get am => 'AM';

  @override
  String get pm => 'PM';

  @override
  String get now => 'Now';

  @override
  String get justNow => 'Just now';

  @override
  String get minuteAgo => '1 minute ago';

  @override
  String minutesAgo(Object count) {
    return '$count minutes ago';
  }

  @override
  String get hourAgo => '1 hour ago';

  @override
  String hoursAgo(Object count) {
    return '$count hours ago';
  }

  @override
  String get dayAgo => '1 day ago';

  @override
  String daysAgo(Object count) {
    return '$count days ago';
  }

  @override
  String get weekAgo => '1 week ago';

  @override
  String weeksAgo(Object count) {
    return '$count weeks ago';
  }

  @override
  String get monthAgo => '1 month ago';

  @override
  String monthsAgo(Object count) {
    return '$count months ago';
  }

  @override
  String get yearAgo => '1 year ago';

  @override
  String yearsAgo(Object count) {
    return '$count years ago';
  }
}
