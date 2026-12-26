// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get appTitle => 'Flowai';

  @override
  String get login => 'Connexion';

  @override
  String get register => 'Inscription';

  @override
  String get email => 'E-mail';

  @override
  String get phone => 'Téléphone';

  @override
  String get password => 'Mot de passe';

  @override
  String get confirmPassword => 'Confirmer le mot de passe';

  @override
  String get name => 'Nom';

  @override
  String get forgotPassword => 'Mot de passe oublié ?';

  @override
  String get loginButton => 'Se Connecter';

  @override
  String get registerButton => 'Créer un Compte';

  @override
  String get orContinueWith => 'Ou continuez avec';

  @override
  String get google => 'Google';

  @override
  String get apple => 'Apple';

  @override
  String get dontHaveAccount => 'Pas de compte ?';

  @override
  String get alreadyHaveAccount => 'Déjà un compte ?';

  @override
  String get signUp => 'S\'inscrire';

  @override
  String get welcomeBack => 'Bon retour';

  @override
  String get createYourAccount => 'Créez votre compte';

  @override
  String get enterYourDetails => 'Entrez vos informations pour commencer';

  @override
  String get selectRole => 'Sélectionnez votre rôle';

  @override
  String get roleClient => 'Passager';

  @override
  String get roleProvider => 'Conducteur';

  @override
  String get roleStoreOwner => 'Propriétaire de Magasin';

  @override
  String get roleDeliveryDriver => 'Livreur';

  @override
  String get vehicleType => 'Type de Véhicule';

  @override
  String get vehicleBrand => 'Marque';

  @override
  String get vehicleModel => 'Modèle';

  @override
  String get vehicleColor => 'Couleur';

  @override
  String get vehicleYear => 'Année';

  @override
  String get vehiclePlate => 'Plaque d\'Immatriculation';

  @override
  String get referralCode => 'Code de Parrainage (optionnel)';

  @override
  String get home => 'Accueil';

  @override
  String get rides => 'Courses';

  @override
  String get wallet => 'Portefeuille';

  @override
  String get profile => 'Profil';

  @override
  String get settings => 'Paramètres';

  @override
  String get logout => 'Déconnexion';

  @override
  String get requestRide => 'Réserver une Course';

  @override
  String get whereTo => 'Où allez-vous ?';

  @override
  String get currentLocation => 'Position Actuelle';

  @override
  String get selectDestination => 'Sélectionner la Destination';

  @override
  String get requesting => 'Demande en cours...';

  @override
  String get findingDriver => 'Recherche d\'un conducteur...';

  @override
  String get driverFound => 'Conducteur trouvé !';

  @override
  String get driverArriving => 'Le conducteur arrive';

  @override
  String get driverArrived => 'Le conducteur est arrivé';

  @override
  String get inTrip => 'En Course';

  @override
  String get tripCompleted => 'Course Terminée';

  @override
  String get rateYourDriver => 'Notez votre conducteur';

  @override
  String get payment => 'Paiement';

  @override
  String get cash => 'Espèces';

  @override
  String get card => 'Carte';

  @override
  String get point => 'Point (Terminal)';

  @override
  String get addCard => 'Ajouter une Carte';

  @override
  String get selectPaymentMethod => 'Sélectionner le Mode de Paiement';

  @override
  String get fare => 'Tarif';

  @override
  String get distance => 'Distance';

  @override
  String get duration => 'Durée';

  @override
  String get cancelRide => 'Annuler la Course';

  @override
  String get confirmCancel => 'Êtes-vous sûr de vouloir annuler ?';

  @override
  String get yesCancel => 'Oui, Annuler';

  @override
  String get noKeep => 'Non, Garder la Course';

  @override
  String get rideCancelled => 'Course Annulée';

  @override
  String get passengerCancelledRideNoticeTitle =>
      'Le passager a annulé la course';

  @override
  String passengerCancellationFeeNotice(String amount) {
    return 'Vous recevrez $amount au titre des frais d\'annulation.';
  }

  @override
  String get passengerCancellationFeeLoading =>
      'Chargement du montant des frais...';

  @override
  String get passengerCancellationDetailsError =>
      'Impossible de charger le montant des frais d\'annulation.';

  @override
  String get passengerCancellationFreeUnderThreshold =>
      'Avant 500 m : aucun frais d\'annulation.';

  @override
  String get cancellationPolicyLearnMore =>
      'En savoir plus sur la politique d\'annulation';

  @override
  String get cancellationNoticeDismiss => 'Fermer';

  @override
  String get driverCancelled => 'Le conducteur a annulé la course';

  @override
  String get noDriversAvailable => 'Aucun conducteur disponible à proximité';

  @override
  String get tryAgain => 'Réessayer';

  @override
  String get destinationRequired => 'Veuillez sélectionner une destination';

  @override
  String get loading => 'Chargement...';

  @override
  String get error => 'Erreur';

  @override
  String get retry => 'Réessayer';

  @override
  String get save => 'Enregistrer';

  @override
  String get edit => 'Modifier';

  @override
  String get delete => 'Supprimer';

  @override
  String get confirm => 'Confirmer';

  @override
  String get cancel => 'Annuler';

  @override
  String get ok => 'OK';

  @override
  String get next => 'Suivant';

  @override
  String get back => 'Retour';

  @override
  String get skip => 'Ignorer';

  @override
  String get done => 'Terminé';

  @override
  String get search => 'Rechercher';

  @override
  String get filter => 'Filtrer';

  @override
  String get sort => 'Trier';

  @override
  String get clear => 'Effacer';

  @override
  String get apply => 'Appliquer';

  @override
  String get language => 'Langue';

  @override
  String get selectLanguage => 'Sélectionner la Langue';

  @override
  String get english => 'Anglais';

  @override
  String get spanish => 'Espagnol';

  @override
  String get french => 'Français';

  @override
  String get portugueseBrazil => 'Portugais (Brésil)';

  @override
  String get portuguesePortugal => 'Portugais (Portugal)';

  @override
  String get notifications => 'Notifications';

  @override
  String get enableNotifications => 'Activer les Notifications';

  @override
  String get pushNotifications => 'Notifications Push';

  @override
  String get emailNotifications => 'Notifications par Email';

  @override
  String get smsNotifications => 'Notifications par SMS';

  @override
  String get privacyPolicy => 'Politique de Confidentialité';

  @override
  String get termsOfService => 'Conditions d\'Utilisation';

  @override
  String get about => 'À Propos';

  @override
  String get version => 'Version';

  @override
  String get help => 'Aide';

  @override
  String get support => 'Support';

  @override
  String get contactUs => 'Nous Contacter';

  @override
  String get inviteFriends => 'Inviter des Amis';

  @override
  String get referralCodeLabel => 'Votre Code de Parrainage';

  @override
  String get earnings => 'Gains';

  @override
  String get todayEarnings => 'Gains d\'Aujourd\'hui';

  @override
  String get weekEarnings => 'Cette Semaine';

  @override
  String get monthEarnings => 'Ce Mois';

  @override
  String get totalEarnings => 'Gains Totaux';

  @override
  String get withdraw => 'Retirer';

  @override
  String get bankAccount => 'Compte Bancaire';

  @override
  String get addBankAccount => 'Ajouter un Compte Bancaire';

  @override
  String get payoutHistory => 'Historique des Retraits';

  @override
  String get pending => 'En Attente';

  @override
  String get completed => 'Terminé';

  @override
  String get failed => 'Échoué';

  @override
  String get processing => 'En Traitement';

  @override
  String get availableBalance => 'Solde Disponible';

  @override
  String get rideHistory => 'Historique des Courses';

  @override
  String get upcomingRides => 'Prochaines Courses';

  @override
  String get pastRides => 'Courses Passées';

  @override
  String get rideDetails => 'Détails de la Course';

  @override
  String get pickupLocation => 'Lieu de Prise en Charge';

  @override
  String get dropoffLocation => 'Lieu de Dépose';

  @override
  String get driverInfo => 'Info du Conducteur';

  @override
  String get vehicleInfo => 'Info du Véhicule';

  @override
  String get licensePlate => 'Plaque d\'Immatriculation';

  @override
  String get driverName => 'Nom du Conducteur';

  @override
  String get driverRating => 'Note du Conducteur';

  @override
  String get yourRating => 'Votre Note';

  @override
  String get addTip => 'Ajouter un Pourboire';

  @override
  String get receipt => 'Reçu';

  @override
  String get downloadReceipt => 'Télécharger le Reçu';

  @override
  String get shareReceipt => 'Partager le Reçu';

  @override
  String get safety => 'Sécurité';

  @override
  String get emergencyButton => 'Bouton d\'Urgence';

  @override
  String get shareTrip => 'Partager la Course';

  @override
  String get trustedContacts => 'Contacts de Confiance';

  @override
  String get addTrustedContact => 'Ajouter un Contact de Confiance';

  @override
  String get verifyIdentity => 'Vérifier l\'Identité';

  @override
  String get verificationPending => 'Vérification en Attente';

  @override
  String get verified => 'Vérifié';

  @override
  String get documents => 'Documents';

  @override
  String get uploadDocument => 'Téléverser un Document';

  @override
  String get documentType => 'Type de Document';

  @override
  String get cnh => 'Permis de Conduire';

  @override
  String get cpf => 'CPF';

  @override
  String get rg => 'RG';

  @override
  String get vehicleRegistration => 'Carte Grise du Véhicule';

  @override
  String get insurance => 'Assurance';

  @override
  String get profilePhoto => 'Photo de Profil';

  @override
  String get takePhoto => 'Prendre une Photo';

  @override
  String get chooseFromGallery => 'Choisir dans la Galerie';

  @override
  String get removePhoto => 'Supprimer la Photo';

  @override
  String get editProfile => 'Modifier le Profil';

  @override
  String get changePassword => 'Changer le Mot de Passe';

  @override
  String get currentPassword => 'Mot de Passe Actuel';

  @override
  String get newPassword => 'Nouveau Mot de Passe';

  @override
  String get confirmNewPassword => 'Confirmer le Nouveau Mot de Passe';

  @override
  String get passwordChanged => 'Mot de passe modifié avec succès';

  @override
  String get accountDeleted => 'Compte Supprimé';

  @override
  String get deleteAccount => 'Supprimer le Compte';

  @override
  String get deleteAccountConfirm =>
      'Êtes-vous sûr ? Cette action est irréversible.';

  @override
  String get offline => 'Hors Ligne';

  @override
  String get online => 'En Ligne';

  @override
  String get goOnline => 'Passer En Ligne';

  @override
  String get goOffline => 'Passer Hors Ligne';

  @override
  String get waitingForRide => 'En Attente de Demandes de Course...';

  @override
  String get acceptRide => 'Accepter la Course';

  @override
  String get declineRide => 'Refuser la Course';

  @override
  String get rideRequest => 'Demande de Course';

  @override
  String get passengerName => 'Nom du Passager';

  @override
  String get passengerRating => 'Note du Passager';

  @override
  String get estimatedFare => 'Tarif Estimé';

  @override
  String get estimatedDistance => 'Distance Estimée';

  @override
  String get estimatedTime => 'Temps Estimé';

  @override
  String get navigateToPickup => 'Naviguer vers la Prise en Charge';

  @override
  String get startTrip => 'Démarrer la Course';

  @override
  String get arrivedAtPickup => 'Arrivé à la Prise en Charge';

  @override
  String get endTrip => 'Terminer la Course';

  @override
  String get tripSummary => 'Résumé de la Course';

  @override
  String get earningsBreakdown => 'Détail des Gains';

  @override
  String get baseFare => 'Tarif de Base';

  @override
  String get distanceFare => 'Tarif par Distance';

  @override
  String get timeFare => 'Tarif par Temps';

  @override
  String get surgeFare => 'Tarif de Pointe';

  @override
  String get platformFee => 'Commission de la Plateforme';

  @override
  String get yourEarnings => 'Vos Gains';

  @override
  String get cashCollected => 'Espèces Encaissées';

  @override
  String get cardPayment => 'Paiement par Carte';

  @override
  String get pointPayment => 'Paiement par Point';

  @override
  String get connectPoint => 'Connecter Point';

  @override
  String get disconnectPoint => 'Déconnecter Point';

  @override
  String get pointDevice => 'Appareil Point';

  @override
  String get selectPointDevice => 'Sélectionner l\'Appareil Point';

  @override
  String get noPointDevice => 'Aucun Point Connecté';

  @override
  String get pointConnected => 'Point Connecté';

  @override
  String get pointDisconnected => 'Point Déconnecté';

  @override
  String get chargePoint => 'Facturer sur Point';

  @override
  String get pointChargeAmount => 'Montant à Facturer';

  @override
  String get pointChargeSuccess => 'Facturation réussie !';

  @override
  String get pointChargeFailed => 'La facturation a échoué. Réessayez.';

  @override
  String get store => 'Magasin';

  @override
  String get myStore => 'Mon Magasin';

  @override
  String get createStore => 'Créer un Magasin';

  @override
  String get storeName => 'Nom du Magasin';

  @override
  String get storeDescription => 'Description';

  @override
  String get storeCategory => 'Catégorie';

  @override
  String get storeAddress => 'Adresse';

  @override
  String get storePhone => 'Téléphone';

  @override
  String get storeWhatsApp => 'WhatsApp';

  @override
  String get storeHours => 'Heures d\'Ouverture';

  @override
  String get storeDelivery => 'Livraison';

  @override
  String get storePickup => 'Retrait en Magasin';

  @override
  String get storeBooking => 'Réservation';

  @override
  String get products => 'Produits';

  @override
  String get addProduct => 'Ajouter un Produit';

  @override
  String get editProduct => 'Modifier un Produit';

  @override
  String get productName => 'Nom du Produit';

  @override
  String get productDescription => 'Description';

  @override
  String get productPrice => 'Prix';

  @override
  String get productImage => 'Image';

  @override
  String get productCategory => 'Catégorie';

  @override
  String get productOptions => 'Options';

  @override
  String get orders => 'Commandes';

  @override
  String get newOrder => 'Nouvelle Commande';

  @override
  String get orderStatus => 'Statut de la Commande';

  @override
  String get orderDetails => 'Détails de la Commande';

  @override
  String get customer => 'Client';

  @override
  String get items => 'Articles';

  @override
  String get quantity => 'Quantité';

  @override
  String get subtotal => 'Sous-total';

  @override
  String get deliveryFee => 'Frais de Livraison';

  @override
  String get total => 'Total';

  @override
  String get prepareOrder => 'Préparer la Commande';

  @override
  String get readyForPickup => 'Prêt pour le Retrait';

  @override
  String get outForDelivery => 'En Livraison';

  @override
  String get delivered => 'Livré';

  @override
  String get cancelOrder => 'Annuler la Commande';

  @override
  String get orderCancelled => 'Commande Annulée';

  @override
  String get appointments => 'Rendez-vous';

  @override
  String get newAppointment => 'Nouveau Rendez-vous';

  @override
  String get appointmentDetails => 'Détails du Rendez-vous';

  @override
  String get service => 'Service';

  @override
  String get professional => 'Professionnel';

  @override
  String get date => 'Date';

  @override
  String get time => 'Heure';

  @override
  String get book => 'Réserver';

  @override
  String get reschedule => 'Replanifier';

  @override
  String get cancelAppointment => 'Annuler le Rendez-vous';

  @override
  String get appointmentConfirmed => 'Rendez-vous Confirmé';

  @override
  String get availability => 'Disponibilité';

  @override
  String get setAvailability => 'Définir la Disponibilité';

  @override
  String get resources => 'Ressources';

  @override
  String get addResource => 'Ajouter une Ressource';

  @override
  String get resourceName => 'Nom de la Ressource';

  @override
  String get resourceType => 'Type';

  @override
  String get resourceCapacity => 'Capacité';

  @override
  String get members => 'Équipe';

  @override
  String get inviteMember => 'Inviter un Membre';

  @override
  String get memberRole => 'Rôle';

  @override
  String get owner => 'Propriétaire';

  @override
  String get manager => 'Gérant';

  @override
  String get staff => 'Employé';

  @override
  String get delivery => 'Livreur';

  @override
  String get removeMember => 'Retirer un Membre';

  @override
  String get analytics => 'Analyses';

  @override
  String get revenue => 'Revenus';

  @override
  String get ordersCount => 'Commandes';

  @override
  String get customers => 'Clients';

  @override
  String get rating => 'Note';

  @override
  String get reviews => 'Avis';

  @override
  String get writeReview => 'Écrire un Avis';

  @override
  String get yourReview => 'Votre Avis';

  @override
  String get submitReview => 'Envoyer l\'Avis';

  @override
  String get thankYouForReview => 'Merci pour votre avis !';

  @override
  String get chat => 'Discussion';

  @override
  String get messages => 'Messages';

  @override
  String get sendMessage => 'Envoyer un Message';

  @override
  String get typeMessage => 'Tapez un message...';

  @override
  String get attachFile => 'Joindre un Fichier';

  @override
  String get attachPhoto => 'Joindre une Photo';

  @override
  String get location => 'Localisation';

  @override
  String get sendLocation => 'Envoyer la Localisation';

  @override
  String get call => 'Appeler';

  @override
  String get videoCall => 'Visio';

  @override
  String get blockUser => 'Bloquer l\'Utilisateur';

  @override
  String get reportUser => 'Signaler l\'Utilisateur';

  @override
  String get accountSettings => 'Paramètres du Compte';

  @override
  String get notificationSettings => 'Paramètres des Notifications';

  @override
  String get privacySettings => 'Paramètres de Confidentialité';

  @override
  String get securitySettings => 'Paramètres de Sécurité';

  @override
  String get appearanceSettings => 'Paramètres d\'Apparence';

  @override
  String get theme => 'Thème';

  @override
  String get lightMode => 'Mode Clair';

  @override
  String get darkMode => 'Mode Sombre';

  @override
  String get systemDefault => 'Défaut du Système';

  @override
  String get fontSize => 'Taille de Police';

  @override
  String get small => 'Petit';

  @override
  String get medium => 'Moyen';

  @override
  String get large => 'Grand';

  @override
  String get mapStyle => 'Style de Carte';

  @override
  String get standard => 'Standard';

  @override
  String get satellite => 'Satellite';

  @override
  String get hybrid => 'Hybride';

  @override
  String get units => 'Unités';

  @override
  String get metric => 'Métrique (km)';

  @override
  String get imperial => 'Impérial (mi)';

  @override
  String get currency => 'Devise';

  @override
  String get brl => 'Real Brésilien (BRL)';

  @override
  String get usd => 'Dollar Américain (USD)';

  @override
  String get eur => 'Euro (EUR)';

  @override
  String get helpCenter => 'Centre d\'Aide';

  @override
  String get faq => 'FAQ';

  @override
  String get contactSupport => 'Contacter le Support';

  @override
  String get liveChat => 'Chat en Direct';

  @override
  String get callSupport => 'Appeler le Support';

  @override
  String get emailSupport => 'Email du Support';

  @override
  String get feedback => 'Commentaires';

  @override
  String get rateApp => 'Noter l\'App';

  @override
  String get shareApp => 'Partager l\'App';

  @override
  String get aboutApp => 'À Propos de l\'App';

  @override
  String get legal => 'Mentions Légales';

  @override
  String get licenses => 'Licences';

  @override
  String get openSourceLicenses => 'Licences Open Source';

  @override
  String get privacyPolicyLink => 'Politique de Confidentialité';

  @override
  String get termsOfServiceLink => 'Conditions d\'Utilisation';

  @override
  String get cookiePolicy => 'Politique des Cookies';

  @override
  String get dataDeletion => 'Demande de Suppression de Données';

  @override
  String get exportData => 'Exporter Mes Données';

  @override
  String get accessibility => 'Accessibilité';

  @override
  String get highContrast => 'Contraste Élevé';

  @override
  String get screenReader => 'Support Lecteur d\'Écran';

  @override
  String get reduceMotion => 'Réduire les Animations';

  @override
  String get zoom => 'Zoom';

  @override
  String get searchPlaceholder => 'Rechercher...';

  @override
  String get noResults => 'Aucun Résultat Trouvé';

  @override
  String get emptyState => 'Rien pour l\'Instant';

  @override
  String get pullToRefresh => 'Tirez pour Actualiser';

  @override
  String get swipeToRefresh => 'Balayez pour Actualiser';

  @override
  String get loadingMore => 'Chargement en Cours...';

  @override
  String get endOfList => 'Fin de la Liste';

  @override
  String get tryAgainLater => 'Réessayez Plus Tard';

  @override
  String get somethingWentWrong => 'Quelque Chose s\'est Mal Passé';

  @override
  String get checkConnection => 'Vérifiez votre Connexion';

  @override
  String get permissionRequired => 'Permission Requise';

  @override
  String get grantPermission => 'Accorder la Permission';

  @override
  String get locationPermission => 'Permission de Localisation Requise';

  @override
  String get nativeDriverGpsSyncTitle => 'Synchronisation GPS';

  @override
  String get nativeDriverGpsSyncWaiting => 'En attente du GPS';

  @override
  String get nativeDriverGpsSyncConfirmed => 'Confirmé et enregistré';

  @override
  String get nativeDriverGpsSyncReceivedNotPersisted => 'Reçu, non enregistré';

  @override
  String get nativeDriverGpsSyncNotConfirmed => 'Non confirmé';

  @override
  String get nativeDriverGpsSyncSent => 'Envoyé par GPS';

  @override
  String get nativeDriverGpsSyncBackendResponse => 'Réponse du serveur';

  @override
  String get nativeDriverGpsSyncNoPayload => 'En attente du premier envoi GPS';

  @override
  String get nativeDriverGpsSyncNoResponse =>
      'En attente de la réponse du serveur';

  @override
  String get clientLocationGpsSyncTitle => 'GPS du client';

  @override
  String get clientLocationGpsSyncExpand => 'Développer les détails GPS';

  @override
  String get clientLocationGpsSyncCollapse => 'Réduire les détails GPS';

  @override
  String get cameraPermission => 'Permission de Caméra Requise';

  @override
  String get storagePermission => 'Permission de Stockage Requise';

  @override
  String get notificationPermission => 'Permission de Notification Requise';

  @override
  String get contactsPermission => 'Permission de Contacts Requise';

  @override
  String get microphonePermission => 'Permission de Microphone Requise';

  @override
  String get bluetoothPermission => 'Permission Bluetooth Requise';

  @override
  String get nearbyDevicesPermission => 'Permission Appareils Proches Requise';

  @override
  String get backgroundLocationPermission =>
      'Localisation en Arrière-plan Requise pour le Suivi des Courses';

  @override
  String get alwaysAllow => 'Toujours Autoriser';

  @override
  String get allowWhileUsing => 'Autoriser Pendant l\'Utilisation';

  @override
  String get deny => 'Refuser';

  @override
  String get openSettings => 'Ouvrir les Paramètres';

  @override
  String permissionExplanation(Object permission) {
    return 'Cette application a besoin de la permission $permission pour fonctionner correctement.';
  }

  @override
  String get updateAvailable => 'Mise à Jour Disponible';

  @override
  String get newVersionAvailable =>
      'Une nouvelle version est disponible. Veuillez mettre à jour.';

  @override
  String get updateNow => 'Mettre à Jour Maintenant';

  @override
  String get later => 'Plus Tard';

  @override
  String get maintenanceMode => 'Mode Maintenance';

  @override
  String get appInMaintenance =>
      'L\'application est en maintenance. Réessayez plus tard.';

  @override
  String estimatedTimeBack(Object time) {
    return 'Temps Estimé de Retour : $time';
  }

  @override
  String get forceUpdateRequired => 'Mise à Jour Requise';

  @override
  String get forceUpdateMessage =>
      'Cette version n\'est plus prise en charge. Mettez à jour pour continuer.';

  @override
  String get biometricAuth => 'Authentification Biométrique';

  @override
  String get enableBiometric => 'Activer la Connexion Biométrique';

  @override
  String get faceId => 'Face ID';

  @override
  String get touchId => 'Touch ID';

  @override
  String get fingerprint => 'Empreinte Digitale';

  @override
  String get pinCode => 'Code PIN';

  @override
  String get setPinCode => 'Définir le Code PIN';

  @override
  String get enterPinCode => 'Entrez le Code PIN';

  @override
  String get confirmPinCode => 'Confirmer le Code PIN';

  @override
  String get pinCodeSet => 'Code PIN Défini avec Succès';

  @override
  String get incorrectPinCode => 'Code PIN Incorrect';

  @override
  String get tooManyAttempts => 'Trop de Tentatives. Réessayez Plus Tard.';

  @override
  String get forgotPinCode => 'Code PIN Oublié ?';

  @override
  String get resetPinCode => 'Réinitialiser le Code PIN';

  @override
  String get emergencyContacts => 'Contacts d\'Urgence';

  @override
  String get addEmergencyContact => 'Ajouter un Contact d\'Urgence';

  @override
  String get emergencyContactName => 'Nom';

  @override
  String get emergencyContactPhone => 'Téléphone';

  @override
  String get emergencyContactRelationship => 'Relation';

  @override
  String get sosActivated => 'SOS Activé';

  @override
  String get sosMessage =>
      'Les services d\'urgence et vos contacts ont été notifiés.';

  @override
  String get sosCancelled => 'SOS Annulé';

  @override
  String get rideSharing => 'Partage de Course';

  @override
  String get shareRideStatus => 'Partager le Statut de la Course';

  @override
  String get shareRideLink => 'Partager le Lien de la Course';

  @override
  String get stopSharing => 'Arrêter le Partage';

  @override
  String get liveLocation => 'Localisation en Direct';

  @override
  String get tracking => 'Suivi en Cours...';

  @override
  String arrivingIn(Object time) {
    return 'Arrivée dans $time';
  }

  @override
  String get minutes => 'minutes';

  @override
  String get seconds => 'secondes';

  @override
  String get hours => 'heures';

  @override
  String get days => 'jours';

  @override
  String get weeks => 'semaines';

  @override
  String get months => 'mois';

  @override
  String get years => 'ans';

  @override
  String get today => 'Aujourd\'hui';

  @override
  String get tomorrow => 'Demain';

  @override
  String get yesterday => 'Hier';

  @override
  String get thisWeek => 'Cette Semaine';

  @override
  String get lastWeek => 'Semaine Dernière';

  @override
  String get thisMonth => 'Ce Mois';

  @override
  String get lastMonth => 'Mois Dernier';

  @override
  String get thisYear => 'Cette Année';

  @override
  String get lastYear => 'Année Dernière';

  @override
  String get january => 'Janvier';

  @override
  String get february => 'Février';

  @override
  String get march => 'Mars';

  @override
  String get april => 'Avril';

  @override
  String get may => 'Mai';

  @override
  String get june => 'Juin';

  @override
  String get july => 'Juillet';

  @override
  String get august => 'Août';

  @override
  String get september => 'Septembre';

  @override
  String get october => 'Octobre';

  @override
  String get november => 'Novembre';

  @override
  String get december => 'Décembre';

  @override
  String get monday => 'Lundi';

  @override
  String get tuesday => 'Mardi';

  @override
  String get wednesday => 'Mercredi';

  @override
  String get thursday => 'Jeudi';

  @override
  String get friday => 'Vendredi';

  @override
  String get saturday => 'Samedi';

  @override
  String get sunday => 'Dimanche';

  @override
  String get am => 'AM';

  @override
  String get pm => 'PM';

  @override
  String get now => 'Maintenant';

  @override
  String get justNow => 'À l\'Instant';

  @override
  String get minuteAgo => 'Il y a 1 minute';

  @override
  String minutesAgo(Object count) {
    return 'Il y a $count minutes';
  }

  @override
  String get hourAgo => 'Il y a 1 heure';

  @override
  String hoursAgo(Object count) {
    return 'Il y a $count heures';
  }

  @override
  String get dayAgo => 'Il y a 1 jour';

  @override
  String daysAgo(Object count) {
    return 'Il y a $count jours';
  }

  @override
  String get weekAgo => 'Il y a 1 semaine';

  @override
  String weeksAgo(Object count) {
    return 'Il y a $count semaines';
  }

  @override
  String get monthAgo => 'Il y a 1 mois';

  @override
  String monthsAgo(Object count) {
    return 'Il y a $count mois';
  }

  @override
  String get yearAgo => 'Il y a 1 an';

  @override
  String yearsAgo(Object count) {
    return 'Il y a $count ans';
  }
}
