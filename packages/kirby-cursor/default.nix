{
    ani2xcursor,
    fetchurl,
    runCommand,
    unzip,
}:
runCommand "kirby-cursor-1.1"
    {
        nativeBuildInputs = [
            ani2xcursor
            unzip
        ];

        src = fetchurl {
            url = "https://github.com/hemu68998-cmyk/kirby-cursor/releases/download/v1/Kirby.zip";
            hash = "sha256-fLbspx52YhXI9xLiFZ4Mzt56GeEZT2OEYTQFFZb9HGA=";
        };

        meta.description = "Kirby HiDPI animated pixel cursor theme converted via ani2xcursor";
    }
    ''
        unzip -q "$src" '*.cursor' -d work
        ani2xcursor work --name Kirby --out build --size 32,64,96,128 --resample nearest
        mkdir -p "$out/share/icons"
        cp -r build/Kirby/xcursor "$out/share/icons/Kirby"
    ''
