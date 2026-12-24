{ stdenv, pkg-config, glib }:
stdenv.mkDerivation {
  pname = "gtk-live-css";
  version = "1";
  src = ./.;
  nativeBuildInputs = [ pkg-config ];
  buildInputs = [ glib ];
  buildPhase = ''
    $CC -shared -fPIC -O2 gtk-live-css.c -o libgtklivecss.so $(pkg-config --cflags --libs gio-2.0) -ldl
  '';
  installPhase = ''
    install -Dm755 libgtklivecss.so $out/lib/gio/modules/libgtklivecss.so
  '';
}
