// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get appTitle => 'Flowai';

  @override
  String get login => 'Iniciar Sesión';

  @override
  String get register => 'Registrarse';

  @override
  String get email => 'Correo Electrónico';

  @override
  String get phone => 'Teléfono';

  @override
  String get password => 'Contraseña';

  @override
  String get confirmPassword => 'Confirmar Contraseña';

  @override
  String get name => 'Nombre';

  @override
  String get forgotPassword => '¿Olvidó su contraseña?';

  @override
  String get loginButton => 'Entrar';

  @override
  String get registerButton => 'Crear Cuenta';

  @override
  String get orContinueWith => 'O continúe con';

  @override
  String get google => 'Google';

  @override
  String get apple => 'Apple';

  @override
  String get dontHaveAccount => '¿No tiene cuenta?';

  @override
  String get alreadyHaveAccount => '¿Ya tiene cuenta?';

  @override
  String get signUp => 'Registrarse';

  @override
  String get welcomeBack => 'Bienvenido de nuevo';

  @override
  String get createYourAccount => 'Cree su cuenta';

  @override
  String get enterYourDetails => 'Ingrese sus datos para comenzar';

  @override
  String get selectRole => 'Seleccione su rol';

  @override
  String get roleClient => 'Pasajero';

  @override
  String get roleProvider => 'Conductor';

  @override
  String get roleStoreOwner => 'Dueño de Tienda';

  @override
  String get roleDeliveryDriver => 'Repartidor';

  @override
  String get vehicleType => 'Tipo de Vehículo';

  @override
  String get vehicleBrand => 'Marca';

  @override
  String get vehicleModel => 'Modelo';

  @override
  String get vehicleColor => 'Color';

  @override
  String get vehicleYear => 'Año';

  @override
  String get vehiclePlate => 'Placa';

  @override
  String get referralCode => 'Código de Referido (opcional)';

  @override
  String get home => 'Inicio';

  @override
  String get rides => 'Viajes';

  @override
  String get wallet => 'Billetera';

  @override
  String get profile => 'Perfil';

  @override
  String get settings => 'Configuración';

  @override
  String get logout => 'Cerrar Sesión';

  @override
  String get requestRide => 'Solicitar Viaje';

  @override
  String get whereTo => '¿A dónde?';

  @override
  String get currentLocation => 'Ubicación Actual';

  @override
  String get selectDestination => 'Seleccionar Destino';

  @override
  String get requesting => 'Solicitando...';

  @override
  String get findingDriver => 'Buscando conductor...';

  @override
  String get driverFound => '¡Conductor encontrado!';

  @override
  String get driverArriving => 'El conductor está llegando';

  @override
  String get driverArrived => 'El conductor ha llegado';

  @override
  String get inTrip => 'En Viaje';

  @override
  String get tripCompleted => 'Viaje Completado';

  @override
  String get rateYourDriver => 'Califique a su conductor';

  @override
  String get payment => 'Pago';

  @override
  String get cash => 'Efectivo';

  @override
  String get card => 'Tarjeta';

  @override
  String get point => 'Point (Terminal)';

  @override
  String get addCard => 'Agregar Tarjeta';

  @override
  String get selectPaymentMethod => 'Seleccionar Método de Pago';

  @override
  String get fare => 'Tarifa';

  @override
  String get distance => 'Distancia';

  @override
  String get duration => 'Duración';

  @override
  String get cancelRide => 'Cancelar Viaje';

  @override
  String get confirmCancel => '¿Está seguro de que desea cancelar?';

  @override
  String get yesCancel => 'Sí, Cancelar';

  @override
  String get noKeep => 'No, Mantener Viaje';

  @override
  String get rideCancelled => 'Viaje Cancelado';

  @override
  String get passengerCancelledRideNoticeTitle =>
      'El pasajero canceló el viaje';

  @override
  String passengerCancellationFeeNotice(String amount) {
    return 'Recibirás $amount como tasa de cancelación.';
  }

  @override
  String get passengerCancellationFeeLoading =>
      'Cargando el valor de la tasa...';

  @override
  String get passengerCancellationDetailsError =>
      'No se pudo cargar el valor de la tasa de cancelación.';

  @override
  String get passengerCancellationFreeUnderThreshold =>
      'Antes de 500 m: no se cobra tasa de cancelación.';

  @override
  String get cancellationPolicyLearnMore =>
      'Más información sobre la política de cancelación';

  @override
  String get cancellationNoticeDismiss => 'Cerrar';

  @override
  String get driverCancelled => 'El conductor canceló el viaje';

  @override
  String get noDriversAvailable => 'No hay conductores disponibles cerca';

  @override
  String get tryAgain => 'Intentar de Nuevo';

  @override
  String get destinationRequired => 'Por favor, seleccione un destino';

  @override
  String get loading => 'Cargando...';

  @override
  String get error => 'Error';

  @override
  String get retry => 'Reintentar';

  @override
  String get save => 'Guardar';

  @override
  String get edit => 'Editar';

  @override
  String get delete => 'Eliminar';

  @override
  String get confirm => 'Confirmar';

  @override
  String get cancel => 'Cancelar';

  @override
  String get ok => 'OK';

  @override
  String get next => 'Siguiente';

  @override
  String get back => 'Atrás';

  @override
  String get skip => 'Saltar';

  @override
  String get done => 'Listo';

  @override
  String get search => 'Buscar';

  @override
  String get filter => 'Filtrar';

  @override
  String get sort => 'Ordenar';

  @override
  String get clear => 'Limpiar';

  @override
  String get apply => 'Aplicar';

  @override
  String get language => 'Idioma';

  @override
  String get selectLanguage => 'Seleccionar Idioma';

  @override
  String get english => 'Inglés';

  @override
  String get spanish => 'Español';

  @override
  String get french => 'Francés';

  @override
  String get portugueseBrazil => 'Portugués (Brasil)';

  @override
  String get portuguesePortugal => 'Portugués (Portugal)';

  @override
  String get notifications => 'Notificaciones';

  @override
  String get enableNotifications => 'Activar Notificaciones';

  @override
  String get pushNotifications => 'Notificaciones Push';

  @override
  String get emailNotifications => 'Notificaciones por Email';

  @override
  String get smsNotifications => 'Notificaciones por SMS';

  @override
  String get privacyPolicy => 'Política de Privacidad';

  @override
  String get termsOfService => 'Términos de Servicio';

  @override
  String get about => 'Acerca de';

  @override
  String get version => 'Versión';

  @override
  String get help => 'Ayuda';

  @override
  String get support => 'Soporte';

  @override
  String get contactUs => 'Contáctenos';

  @override
  String get inviteFriends => 'Invitar Amigos';

  @override
  String get referralCodeLabel => 'Su Código de Referido';

  @override
  String get earnings => 'Ganancias';

  @override
  String get todayEarnings => 'Ganancias de Hoy';

  @override
  String get weekEarnings => 'Esta Semana';

  @override
  String get monthEarnings => 'Este Mes';

  @override
  String get totalEarnings => 'Ganancias Totales';

  @override
  String get withdraw => 'Retirar';

  @override
  String get bankAccount => 'Cuenta Bancaria';

  @override
  String get addBankAccount => 'Agregar Cuenta Bancaria';

  @override
  String get payoutHistory => 'Historial de Retiros';

  @override
  String get pending => 'Pendiente';

  @override
  String get completed => 'Completado';

  @override
  String get failed => 'Fallido';

  @override
  String get processing => 'Procesando';

  @override
  String get availableBalance => 'Saldo Disponible';

  @override
  String get rideHistory => 'Historial de Viajes';

  @override
  String get upcomingRides => 'Próximos Viajes';

  @override
  String get pastRides => 'Viajes Pasados';

  @override
  String get rideDetails => 'Detalles del Viaje';

  @override
  String get pickupLocation => 'Ubicación de Recogida';

  @override
  String get dropoffLocation => 'Ubicación de Destino';

  @override
  String get driverInfo => 'Info del Conductor';

  @override
  String get vehicleInfo => 'Info del Vehículo';

  @override
  String get licensePlate => 'Placa';

  @override
  String get driverName => 'Nombre del Conductor';

  @override
  String get driverRating => 'Calificación del Conductor';

  @override
  String get yourRating => 'Su Calificación';

  @override
  String get addTip => 'Agregar Propina';

  @override
  String get receipt => 'Recibo';

  @override
  String get downloadReceipt => 'Descargar Recibo';

  @override
  String get shareReceipt => 'Compartir Recibo';

  @override
  String get safety => 'Seguridad';

  @override
  String get emergencyButton => 'Botón de Emergencia';

  @override
  String get shareTrip => 'Compartir Viaje';

  @override
  String get trustedContacts => 'Contactos de Confianza';

  @override
  String get addTrustedContact => 'Agregar Contacto de Confianza';

  @override
  String get verifyIdentity => 'Verificar Identidad';

  @override
  String get verificationPending => 'Verificación Pendiente';

  @override
  String get verified => 'Verificado';

  @override
  String get documents => 'Documentos';

  @override
  String get uploadDocument => 'Subir Documento';

  @override
  String get documentType => 'Tipo de Documento';

  @override
  String get cnh => 'Licencia de Conducir';

  @override
  String get cpf => 'CPF';

  @override
  String get rg => 'RG';

  @override
  String get vehicleRegistration => 'Registro del Vehículo';

  @override
  String get insurance => 'Seguro';

  @override
  String get profilePhoto => 'Foto de Perfil';

  @override
  String get takePhoto => 'Tomar Foto';

  @override
  String get chooseFromGallery => 'Elegir de la Galería';

  @override
  String get removePhoto => 'Eliminar Foto';

  @override
  String get editProfile => 'Editar Perfil';

  @override
  String get changePassword => 'Cambiar Contraseña';

  @override
  String get currentPassword => 'Contraseña Actual';

  @override
  String get newPassword => 'Nueva Contraseña';

  @override
  String get confirmNewPassword => 'Confirmar Nueva Contraseña';

  @override
  String get passwordChanged => 'Contraseña cambiada exitosamente';

  @override
  String get accountDeleted => 'Cuenta Eliminada';

  @override
  String get deleteAccount => 'Eliminar Cuenta';

  @override
  String get deleteAccountConfirm =>
      '¿Está seguro? Esta acción no se puede deshacer.';

  @override
  String get offline => 'Sin Conexión';

  @override
  String get online => 'En Línea';

  @override
  String get goOnline => 'Conectarse';

  @override
  String get goOffline => 'Desconectarse';

  @override
  String get waitingForRide => 'Esperando solicitudes de viaje...';

  @override
  String get acceptRide => 'Aceptar Viaje';

  @override
  String get declineRide => 'Rechazar Viaje';

  @override
  String get rideRequest => 'Solicitud de Viaje';

  @override
  String get passengerName => 'Nombre del Pasajero';

  @override
  String get passengerRating => 'Calificación del Pasajero';

  @override
  String get estimatedFare => 'Tarifa Estimada';

  @override
  String get estimatedDistance => 'Distancia Estimada';

  @override
  String get estimatedTime => 'Tiempo Estimado';

  @override
  String get navigateToPickup => 'Navegar a Recogida';

  @override
  String get startTrip => 'Iniciar Viaje';

  @override
  String get arrivedAtPickup => 'Llegó a Recogida';

  @override
  String get endTrip => 'Finalizar Viaje';

  @override
  String get tripSummary => 'Resumen del Viaje';

  @override
  String get earningsBreakdown => 'Desglose de Ganancias';

  @override
  String get baseFare => 'Tarifa Base';

  @override
  String get distanceFare => 'Tarifa por Distancia';

  @override
  String get timeFare => 'Tarifa por Tiempo';

  @override
  String get surgeFare => 'Tarifa de Demanda';

  @override
  String get platformFee => 'Comisión de la Plataforma';

  @override
  String get yourEarnings => 'Sus Ganancias';

  @override
  String get cashCollected => 'Efectivo Recaudado';

  @override
  String get cardPayment => 'Pago con Tarjeta';

  @override
  String get pointPayment => 'Pago con Point';

  @override
  String get connectPoint => 'Conectar Point';

  @override
  String get disconnectPoint => 'Desconectar Point';

  @override
  String get pointDevice => 'Dispositivo Point';

  @override
  String get selectPointDevice => 'Seleccionar Dispositivo Point';

  @override
  String get noPointDevice => 'Sin Point Conectado';

  @override
  String get pointConnected => 'Point Conectado';

  @override
  String get pointDisconnected => 'Point Desconectado';

  @override
  String get chargePoint => 'Cobrar con Point';

  @override
  String get pointChargeAmount => 'Monto a Cobrar';

  @override
  String get pointChargeSuccess => '¡Cobro exitoso!';

  @override
  String get pointChargeFailed => 'El cobro falló. Intente de nuevo.';

  @override
  String get store => 'Tienda';

  @override
  String get myStore => 'Mi Tienda';

  @override
  String get createStore => 'Crear Tienda';

  @override
  String get storeName => 'Nombre de la Tienda';

  @override
  String get storeDescription => 'Descripción';

  @override
  String get storeCategory => 'Categoría';

  @override
  String get storeAddress => 'Dirección';

  @override
  String get storePhone => 'Teléfono';

  @override
  String get storeWhatsApp => 'WhatsApp';

  @override
  String get storeHours => 'Horario de Atención';

  @override
  String get storeDelivery => 'Envío';

  @override
  String get storePickup => 'Retiro en Tienda';

  @override
  String get storeBooking => 'Reserva';

  @override
  String get products => 'Productos';

  @override
  String get addProduct => 'Agregar Producto';

  @override
  String get editProduct => 'Editar Producto';

  @override
  String get productName => 'Nombre del Producto';

  @override
  String get productDescription => 'Descripción';

  @override
  String get productPrice => 'Precio';

  @override
  String get productImage => 'Imagen';

  @override
  String get productCategory => 'Categoría';

  @override
  String get productOptions => 'Opciones';

  @override
  String get orders => 'Pedidos';

  @override
  String get newOrder => 'Nuevo Pedido';

  @override
  String get orderStatus => 'Estado del Pedido';

  @override
  String get orderDetails => 'Detalles del Pedido';

  @override
  String get customer => 'Cliente';

  @override
  String get items => 'Artículos';

  @override
  String get quantity => 'Cantidad';

  @override
  String get subtotal => 'Subtotal';

  @override
  String get deliveryFee => 'Costo de Envío';

  @override
  String get total => 'Total';

  @override
  String get prepareOrder => 'Preparar Pedido';

  @override
  String get readyForPickup => 'Listo para Retiro';

  @override
  String get outForDelivery => 'En Camino';

  @override
  String get delivered => 'Entregado';

  @override
  String get cancelOrder => 'Cancelar Pedido';

  @override
  String get orderCancelled => 'Pedido Cancelado';

  @override
  String get appointments => 'Citas';

  @override
  String get newAppointment => 'Nueva Cita';

  @override
  String get appointmentDetails => 'Detalles de la Cita';

  @override
  String get service => 'Servicio';

  @override
  String get professional => 'Profesional';

  @override
  String get date => 'Fecha';

  @override
  String get time => 'Hora';

  @override
  String get book => 'Reservar';

  @override
  String get reschedule => 'Reprogramar';

  @override
  String get cancelAppointment => 'Cancelar Cita';

  @override
  String get appointmentConfirmed => 'Cita Confirmada';

  @override
  String get availability => 'Disponibilidad';

  @override
  String get setAvailability => 'Establecer Disponibilidad';

  @override
  String get resources => 'Recursos';

  @override
  String get addResource => 'Agregar Recurso';

  @override
  String get resourceName => 'Nombre del Recurso';

  @override
  String get resourceType => 'Tipo';

  @override
  String get resourceCapacity => 'Capacidad';

  @override
  String get members => 'Equipo';

  @override
  String get inviteMember => 'Invitar Miembro';

  @override
  String get memberRole => 'Rol';

  @override
  String get owner => 'Propietario';

  @override
  String get manager => 'Gerente';

  @override
  String get staff => 'Personal';

  @override
  String get delivery => 'Repartidor';

  @override
  String get removeMember => 'Eliminar Miembro';

  @override
  String get analytics => 'Análisis';

  @override
  String get revenue => 'Ingresos';

  @override
  String get ordersCount => 'Pedidos';

  @override
  String get customers => 'Clientes';

  @override
  String get rating => 'Calificación';

  @override
  String get reviews => 'Reseñas';

  @override
  String get writeReview => 'Escribir Reseña';

  @override
  String get yourReview => 'Su Reseña';

  @override
  String get submitReview => 'Enviar Reseña';

  @override
  String get thankYouForReview => '¡Gracias por su reseña!';

  @override
  String get chat => 'Chat';

  @override
  String get messages => 'Mensajes';

  @override
  String get sendMessage => 'Enviar Mensaje';

  @override
  String get typeMessage => 'Escriba un mensaje...';

  @override
  String get attachFile => 'Adjuntar Archivo';

  @override
  String get attachPhoto => 'Adjuntar Foto';

  @override
  String get location => 'Ubicación';

  @override
  String get sendLocation => 'Enviar Ubicación';

  @override
  String get call => 'Llamar';

  @override
  String get videoCall => 'Videollamada';

  @override
  String get blockUser => 'Bloquear Usuario';

  @override
  String get reportUser => 'Reportar Usuario';

  @override
  String get accountSettings => 'Configuración de Cuenta';

  @override
  String get notificationSettings => 'Configuración de Notificaciones';

  @override
  String get privacySettings => 'Configuración de Privacidad';

  @override
  String get securitySettings => 'Configuración de Seguridad';

  @override
  String get appearanceSettings => 'Configuración de Apariencia';

  @override
  String get theme => 'Tema';

  @override
  String get lightMode => 'Modo Claro';

  @override
  String get darkMode => 'Modo Oscuro';

  @override
  String get systemDefault => 'Predeterminado del Sistema';

  @override
  String get fontSize => 'Tamaño de Fuente';

  @override
  String get small => 'Pequeño';

  @override
  String get medium => 'Mediano';

  @override
  String get large => 'Grande';

  @override
  String get mapStyle => 'Estilo del Mapa';

  @override
  String get standard => 'Estándar';

  @override
  String get satellite => 'Satélite';

  @override
  String get hybrid => 'Híbrido';

  @override
  String get units => 'Unidades';

  @override
  String get metric => 'Métrico (km)';

  @override
  String get imperial => 'Imperial (mi)';

  @override
  String get currency => 'Moneda';

  @override
  String get brl => 'Real Brasileño (BRL)';

  @override
  String get usd => 'Dólar Estadounidense (USD)';

  @override
  String get eur => 'Euro (EUR)';

  @override
  String get helpCenter => 'Centro de Ayuda';

  @override
  String get faq => 'Preguntas Frecuentes';

  @override
  String get contactSupport => 'Contactar Soporte';

  @override
  String get liveChat => 'Chat en Vivo';

  @override
  String get callSupport => 'Llamar a Soporte';

  @override
  String get emailSupport => 'Email de Soporte';

  @override
  String get feedback => 'Comentarios';

  @override
  String get rateApp => 'Calificar App';

  @override
  String get shareApp => 'Compartir App';

  @override
  String get aboutApp => 'Sobre la App';

  @override
  String get legal => 'Legal';

  @override
  String get licenses => 'Licencias';

  @override
  String get openSourceLicenses => 'Licencias de Código Abierto';

  @override
  String get privacyPolicyLink => 'Política de Privacidad';

  @override
  String get termsOfServiceLink => 'Términos de Servicio';

  @override
  String get cookiePolicy => 'Política de Cookies';

  @override
  String get dataDeletion => 'Solicitud de Eliminación de Datos';

  @override
  String get exportData => 'Exportar Mis Datos';

  @override
  String get accessibility => 'Accesibilidad';

  @override
  String get highContrast => 'Alto Contraste';

  @override
  String get screenReader => 'Soporte para Lector de Pantalla';

  @override
  String get reduceMotion => 'Reducir Animaciones';

  @override
  String get zoom => 'Zoom';

  @override
  String get searchPlaceholder => 'Buscar...';

  @override
  String get noResults => 'No se encontraron resultados';

  @override
  String get emptyState => 'No hay nada aquí aún';

  @override
  String get pullToRefresh => 'Tire para actualizar';

  @override
  String get swipeToRefresh => 'Deslice para actualizar';

  @override
  String get loadingMore => 'Cargando más...';

  @override
  String get endOfList => 'Fin de la lista';

  @override
  String get tryAgainLater => 'Intente más tarde';

  @override
  String get somethingWentWrong => 'Algo salió mal';

  @override
  String get checkConnection => 'Verifique su conexión';

  @override
  String get permissionRequired => 'Permiso Requerido';

  @override
  String get grantPermission => 'Conceder Permiso';

  @override
  String get locationPermission => 'Se necesita permiso de ubicación';

  @override
  String get nativeDriverGpsSyncTitle => 'Sincronización del GPS';

  @override
  String get nativeDriverGpsSyncWaiting => 'Esperando GPS';

  @override
  String get nativeDriverGpsSyncConfirmed => 'Confirmado y guardado';

  @override
  String get nativeDriverGpsSyncReceivedNotPersisted => 'Recibido, no guardado';

  @override
  String get nativeDriverGpsSyncNotConfirmed => 'No confirmado';

  @override
  String get nativeDriverGpsSyncSent => 'Enviado por el GPS';

  @override
  String get nativeDriverGpsSyncBackendResponse => 'Respuesta del servidor';

  @override
  String get nativeDriverGpsSyncNoPayload =>
      'Esperando el primer envío del GPS';

  @override
  String get nativeDriverGpsSyncNoResponse =>
      'Esperando respuesta del servidor';

  @override
  String get clientLocationGpsSyncTitle => 'GPS del cliente';

  @override
  String get clientLocationGpsSyncExpand => 'Expandir detalles del GPS';

  @override
  String get clientLocationGpsSyncCollapse => 'Contraer detalles del GPS';

  @override
  String get cameraPermission => 'Se necesita permiso de cámara';

  @override
  String get storagePermission => 'Se necesita permiso de almacenamiento';

  @override
  String get notificationPermission => 'Se necesita permiso de notificaciones';

  @override
  String get contactsPermission => 'Se necesita permiso de contactos';

  @override
  String get microphonePermission => 'Se necesita permiso de micrófono';

  @override
  String get bluetoothPermission => 'Se necesita permiso de bluetooth';

  @override
  String get nearbyDevicesPermission =>
      'Se necesita permiso de dispositivos cercanos';

  @override
  String get backgroundLocationPermission =>
      'Se necesita ubicación en segundo plano para rastreo de viajes';

  @override
  String get alwaysAllow => 'Permitir Siempre';

  @override
  String get allowWhileUsing => 'Permitir Mientras se Usa';

  @override
  String get deny => 'Denegar';

  @override
  String get openSettings => 'Abrir Configuración';

  @override
  String permissionExplanation(Object permission) {
    return 'Esta app necesita permiso para $permission para funcionar correctamente.';
  }

  @override
  String get updateAvailable => 'Actualización Disponible';

  @override
  String get newVersionAvailable =>
      'Hay una nueva versión disponible. Por favor, actualice.';

  @override
  String get updateNow => 'Actualizar Ahora';

  @override
  String get later => 'Después';

  @override
  String get maintenanceMode => 'Modo de Mantenimiento';

  @override
  String get appInMaintenance =>
      'La app está en mantenimiento. Intente más tarde.';

  @override
  String estimatedTimeBack(Object time) {
    return 'Tiempo estimado de vuelta: $time';
  }

  @override
  String get forceUpdateRequired => 'Actualización Requerida';

  @override
  String get forceUpdateMessage =>
      'Esta versión ya no es compatible. Actualice para continuar.';

  @override
  String get biometricAuth => 'Autenticación Biométrica';

  @override
  String get enableBiometric => 'Activar Inicio de Sesión Biométrico';

  @override
  String get faceId => 'Face ID';

  @override
  String get touchId => 'Touch ID';

  @override
  String get fingerprint => 'Huella Digital';

  @override
  String get pinCode => 'Código PIN';

  @override
  String get setPinCode => 'Establecer Código PIN';

  @override
  String get enterPinCode => 'Ingrese Código PIN';

  @override
  String get confirmPinCode => 'Confirmar Código PIN';

  @override
  String get pinCodeSet => 'Código PIN establecido correctamente';

  @override
  String get incorrectPinCode => 'Código PIN Incorrecto';

  @override
  String get tooManyAttempts => 'Demasiados intentos. Intente más tarde.';

  @override
  String get forgotPinCode => '¿Olvidó el PIN?';

  @override
  String get resetPinCode => 'Restablecer PIN';

  @override
  String get emergencyContacts => 'Contactos de Emergencia';

  @override
  String get addEmergencyContact => 'Agregar Contacto de Emergencia';

  @override
  String get emergencyContactName => 'Nombre';

  @override
  String get emergencyContactPhone => 'Teléfono';

  @override
  String get emergencyContactRelationship => 'Relación';

  @override
  String get sosActivated => 'SOS Activado';

  @override
  String get sosMessage =>
      'Servicios de emergencia y sus contactos han sido notificados.';

  @override
  String get sosCancelled => 'SOS Cancelado';

  @override
  String get rideSharing => 'Compartir Viaje';

  @override
  String get shareRideStatus => 'Compartir Estado del Viaje';

  @override
  String get shareRideLink => 'Compartir Enlace del Viaje';

  @override
  String get stopSharing => 'Dejar de Compartir';

  @override
  String get liveLocation => 'Ubicación en Vivo';

  @override
  String get tracking => 'Rastreando...';

  @override
  String arrivingIn(Object time) {
    return 'Llegando en $time';
  }

  @override
  String get minutes => 'minutos';

  @override
  String get seconds => 'segundos';

  @override
  String get hours => 'horas';

  @override
  String get days => 'días';

  @override
  String get weeks => 'semanas';

  @override
  String get months => 'meses';

  @override
  String get years => 'años';

  @override
  String get today => 'Hoy';

  @override
  String get tomorrow => 'Mañana';

  @override
  String get yesterday => 'Ayer';

  @override
  String get thisWeek => 'Esta Semana';

  @override
  String get lastWeek => 'Semana Pasada';

  @override
  String get thisMonth => 'Este Mes';

  @override
  String get lastMonth => 'Mes Pasado';

  @override
  String get thisYear => 'Este Año';

  @override
  String get lastYear => 'Año Pasado';

  @override
  String get january => 'Enero';

  @override
  String get february => 'Febrero';

  @override
  String get march => 'Marzo';

  @override
  String get april => 'Abril';

  @override
  String get may => 'Mayo';

  @override
  String get june => 'Junio';

  @override
  String get july => 'Julio';

  @override
  String get august => 'Agosto';

  @override
  String get september => 'Septiembre';

  @override
  String get october => 'Octubre';

  @override
  String get november => 'Noviembre';

  @override
  String get december => 'Diciembre';

  @override
  String get monday => 'Lunes';

  @override
  String get tuesday => 'Martes';

  @override
  String get wednesday => 'Miércoles';

  @override
  String get thursday => 'Jueves';

  @override
  String get friday => 'Viernes';

  @override
  String get saturday => 'Sábado';

  @override
  String get sunday => 'Domingo';

  @override
  String get am => 'AM';

  @override
  String get pm => 'PM';

  @override
  String get now => 'Ahora';

  @override
  String get justNow => 'Justo Ahora';

  @override
  String get minuteAgo => 'Hace 1 minuto';

  @override
  String minutesAgo(Object count) {
    return 'Hace $count minutos';
  }

  @override
  String get hourAgo => 'Hace 1 hora';

  @override
  String hoursAgo(Object count) {
    return 'Hace $count horas';
  }

  @override
  String get dayAgo => 'Hace 1 día';

  @override
  String daysAgo(Object count) {
    return 'Hace $count días';
  }

  @override
  String get weekAgo => 'Hace 1 semana';

  @override
  String weeksAgo(Object count) {
    return 'Hace $count semanas';
  }

  @override
  String get monthAgo => 'Hace 1 mes';

  @override
  String monthsAgo(Object count) {
    return 'Hace $count meses';
  }

  @override
  String get yearAgo => 'Hace 1 año';

  @override
  String yearsAgo(Object count) {
    return 'Hace $count años';
  }
}
