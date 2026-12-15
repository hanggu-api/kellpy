bool shouldKeepRegistrationOpen({
  required String location,
  required bool loading,
  required bool hasError,
}) => location == '/register' && (loading || hasError);
