/// Compile-time development opt-in only. Missing configuration is strict TLS;
/// release and profile builds ignore the opt-in, even when explicitly supplied.
/// Never use the development exception for a production validation client.
const bool allowDevelopmentSelfSigned =
    !bool.fromEnvironment('dart.vm.product') &&
    !bool.fromEnvironment('dart.vm.profile') &&
    bool.fromEnvironment('APPWRITE_ALLOW_SELF_SIGNED', defaultValue: false);
