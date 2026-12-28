{
    ani2xcursor,
    runCommand,
    unzip,
}:
runCommand "kirby-cursor-1.1"
    {
        nativeBuildInputs = [
            ani2xcursor
            unzip
        ];

        src = ./Kirby.zip;

        meta.description = "Kirby HiDPI animated pixel cursor theme converted via ani2xcursor";
    }
    ''
        unzip -q "$src" '*.cursor' -d work
        ani2xcursor work --name Kirby --out build --size 32,64,96,128 --resample nearest
        mkdir -p "$out/share/icons"
        cp -r build/Kirby/xcursor "$out/share/icons/Kirby"
    ''
