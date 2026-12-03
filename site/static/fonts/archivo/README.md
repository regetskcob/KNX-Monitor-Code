# Archivo

Headline font of busclear.de and the PDFs built from the site style (the redesign
of November 2026). Variable font (axes `wdth` 62–125, `wght` 100–900), cut to Latin
and packed as WOFF2 with fonttools:

    pyftsubset "Archivo[wdth,wght].ttf" --unicodes="U+0000-00FF,U+0131,U+0152-0153,U+02BB-02BC,U+02C6,U+02DA,U+02DC,U+2000-206F,U+2074,U+20AC,U+2122,U+2190-2193,U+2212,U+2215,U+FEFF,U+FFFD" --layout-features='*' --flavor=woff2 --output-file=Archivo.woff2

Source: https://github.com/google/fonts/tree/main/ofl/archivo (Omnibus-Type),
SIL Open Font License 1.1 (`OFL.txt`).
