# disable-ia

Interface locale pour les images que vous avez générées vous-même. L'application s'appelle **RAIW**. Elle retire une marque visible connue, les métadonnées d'IA, et, sur une carte NVIDIA, elle peut régénérer les pixels porteurs d'un SynthID.

Tout se passe sur votre ordinateur. La page web écoute `http://127.0.0.1:8765/` et n'envoie pas les images ailleurs. Le moteur est [remove-ai-watermarks](https://github.com/wiltodelta/remove-ai-watermarks) (Apache-2.0, Victor Kuznetsov). Ce dépôt est l'interface : application Mac, page web, Windows, et Windows pour les cartes RTX, y compris le RTX Spark.

**[Télécharger la 1.0.0](https://github.com/Ulrichfr/disable-ia/releases/latest)** · **[Tutoriel détaillé](docs/tuto-web.md)**

## Ce que fait chaque traitement

| Traitement | Ce qu'il fait |
| --- | --- |
| **Nettoyer** | Retire une marque visible connue, puis les métadonnées d'IA, puis relit le fichier. C'est le choix de départ. |
| **Marques visibles** | Retire un logo ou un texte connu du moteur (Gemini, Doubao, Kling, et les autres détecteurs). |
| **Métadonnées** | Retire C2PA, EXIF, XMP, IPTC et les étiquettes AIGC. Les pixels restent ceux du fichier. |
| **Identifier** | Lit les signaux et n'écrit aucun fichier. |
| **SynthID** | Régénère l'image avec le profil Google sur un GPU NVIDIA, puis retire les métadonnées. La case n'apparaît que si PyTorch voit la carte. |

Un zip d'images est accepté partout. La page renvoie un zip de résultats. Sur Mac, **Zip des résultats** écrit l'archive dans le dossier de sortie. Les originaux ne sont pas écrasés.

## Ce qui reste vrai après un passage

Le contrôle local dit si un signal qu'il sait lire est encore dans le fichier. Une provenance inconnue veut dire que ces métadonnées et cette marque visible ne sont plus lisibles. Le moteur ne déclare jamais une photo naturelle.

Le SynthID dans les pixels se retire en régénérant l'image. Cette étape demande NVIDIA CUDA. Sur un Mac, elle n'est pas lancée, et un résultat **Traité** ne veut pas dire que ce filigrane a disparu. Le programme n'a pas de décodeur SynthID : il peut lancer la régénération, il ne peut pas la confirmer ensuite.

Un logo que le moteur ne connaît pas reste en place. Les filigranes d'agences photo et les images qui ne vous appartiennent pas sont hors sujet.

## Choisir une archive

| Archive | Machine | Rôle |
| --- | --- | --- |
| `RAIW-mac.dmg` | Mac, macOS 14 ou plus récent | Glisser RAIW vers Applications. Le premier lancement installe le moteur. |
| `RAIW-mac.zip` | Mac | La même application, sans image disque. |
| `RAIW-web.zip` | Mac | La page seule. Double-clic sur `install.command`. |
| `RAIW-windows.zip` | Windows | La page, sans PyTorch CUDA. `installer.bat`, puis `RAIW.bat`. |
| `RAIW-windows-nvidia.zip` | Windows, carte RTX | La même page, avec SynthID. PC x64 : PyTorch CUDA 12.8. RTX Spark (Windows ARM) : PyTorch CUDA 13.4 natif. |

L'application Swift ne se compile pas pour Windows. Sur Windows, RAIW est la page web lancée sur le PC. L'installeur Windows n'a pas été exécuté depuis le Mac qui a préparé ces archives : la vérification CUDA se fait à la fin de `installer.bat`, sur la machine qui a la carte.

## Trois démarrages

**Mac.** Ouvrez `RAIW-mac.dmg`, glissez RAIW vers Applications. Au premier lancement, clic droit sur l'application, puis **Ouvrir**. Cliquez sur **Installer le moteur**, déposez vos images, laissez **Nettoyer**, lancez. Les résultats vont dans `~/Pictures/RAIW`.

**Windows, sans carte NVIDIA.** Décompressez `RAIW-windows.zip`. Installez [Git pour Windows](https://git-scm.com/download/win) si `git` est inconnu. Double-cliquez sur `installer.bat`, attendez la fin, puis sur `RAIW.bat`.

**RTX, y compris le RTX Spark.** Décompressez `RAIW-windows-nvidia.zip`, pas l'archive web du Mac. Double-cliquez sur `installer.bat`. Quand la fenêtre affiche le nom de la carte, lancez `RAIW.bat`. Le traitement **SynthID** apparaît en haut de la page. Le pas à pas, le pilote et la différence entre un PC x64 et le Spark sont dans le [tutoriel](docs/tuto-web.md).

## Mettre à jour

Le bouton **Mettre à jour**, dans l'application et sur la page, met à jour le moteur [remove-ai-watermarks](https://github.com/wiltodelta/remove-ai-watermarks). Il ne met pas à jour cette interface. Pour une nouvelle version de RAIW, reprenez l'archive sur la page [Releases](https://github.com/Ulrichfr/disable-ia/releases).

Sur un RTX Spark, ce bouton réinstalle le wheel ARM `torch 2.14.0+cu134`. Il ne le remplace pas par le wheel x64.

## Compiler sur Mac

Xcode et Swift 6 suffisent. [uv](https://docs.astral.sh/uv/) installe Python 3.12 au premier lancement.

```bash
git clone https://github.com/Ulrichfr/disable-ia.git
cd disable-ia
make test
make app
```

`make app` signe l'application localement et la copie dans `~/Applications`. `make package` reconstruit les cinq archives dans `dist/`. `make verify` contrôle le retrait de métadonnées plantées pour l'essai. Sur un Mac sans NVIDIA, la partie SynthID de cet essai s'arrête avant de modifier l'image : c'est le comportement prévu.

Le tutoriel complet, avec chaque écran, les archives zip, le réseau local et le dépannage, est dans [docs/tuto-web.md](docs/tuto-web.md). Chaque archive le recopie sous le nom `TUTO.md`.

## Licence

L'interface de ce dépôt accompagne un usage personnel sur vos propres images. Le moteur téléchargé par l'installeur reste celui de Victor Kuznetsov, sous [Apache-2.0](https://github.com/wiltodelta/remove-ai-watermarks/blob/main/LICENSE). Il n'est pas recopié dans ce dépôt : l'installation en fait une copie partielle sur la machine.
