# Tutoriel RAIW

RAIW traite des images sur votre ordinateur. La page du navigateur et l'application Mac parlent au même moteur. Rien n'est envoyé sur Internet pendant le traitement : le service écoute cette machine, à l'adresse http://127.0.0.1:8765/.

Le moteur sert pour les images que vous avez générées. Il ne vise pas les filigranes d'agences photo, ni les contenus qui ne vous appartiennent pas.

Le moteur lui-même est le projet [remove-ai-watermarks](https://github.com/wiltodelta/remove-ai-watermarks). RAIW est l'interface. Le bouton **Mettre à jour** met à jour ce moteur. Pour une nouvelle interface, reprenez l'archive sur https://github.com/Ulrichfr/disable-ia/releases.

## 1. Choisir le bon paquet

| Vous êtes sur | Archive | Ce que vous obtenez |
| --- | --- | --- |
| Mac, et vous voulez l'application | `RAIW-mac.dmg` | RAIW dans le dossier Applications. |
| Mac, et vous voulez seulement la page | `RAIW-web.zip` | Un double-clic sur `install.command`. |
| Windows, sans carte NVIDIA | `RAIW-windows.zip` | La page. Nettoyer, marques visibles, métadonnées, identifier. |
| Windows avec une RTX 20, 30, 40 ou 50 | `RAIW-windows-nvidia.zip` | La même page, plus le traitement SynthID. PyTorch CUDA 12.8. |
| RTX Spark (Windows 11 sur ARM) | `RAIW-windows-nvidia.zip` | La même page. L'installeur reconnaît ARM et pose PyTorch CUDA 13.4 natif. |

`RAIW-web.zip` est le paquet Mac. Il ne s'installe pas sur le Spark. Le DGX Spark, sous Linux, n'est pas ce paquet non plus : le RTX Spark visé ici est le PC Windows sur ARM.

## 2. Installer sur Mac

### L'application

1. Ouvrez `RAIW-mac.dmg`.
2. Glissez **RAIW** vers le dossier **Applications**.
3. Au premier lancement, macOS peut bloquer une application signée localement. Clic droit sur RAIW, puis **Ouvrir**, puis confirmez.
4. Cliquez sur **Installer le moteur**. Il faut une connexion. Le script installe [uv](https://docs.astral.sh/uv/) s'il manque, Python 3.12, et une copie partielle du moteur dans `~/Library/Application Support/RAIW`.
5. Déposez des images, un dossier ou un zip. Le dossier de sortie proposé est `~/Pictures/RAIW`.
6. Laissez **Nettoyer**, puis lancez.

Les originaux ne sont pas écrasés. Si un résultat porterait le même nom qu'un fichier déjà présent, RAIW ajoute un suffixe.

**Zip des résultats** écrit une archive `RAIW-` suivie de la date, dans le dossier de sortie. **Service web** ouvre la page de ce tutoriel sur la même machine. **Mettre à jour** récupère la dernière version du moteur.

### La page seule

1. Décompressez `RAIW-web.zip`.
2. Double-cliquez sur `install.command`.
3. Si macOS bloque le fichier, clic droit, puis **Ouvrir**.
4. Au premier lancement, le Terminal installe le moteur. Laissez cette fenêtre ouverte : c'est le service.
5. Le navigateur s'ouvre sur http://127.0.0.1:8765/.

Depuis les sources, dans le dossier du dépôt :

```bash
scripts/bootstrap-engine.sh
scripts/serve.sh
```

Puis ouvrez http://127.0.0.1:8765/.

## 3. Installer sur Windows

1. Installez [Git pour Windows](https://git-scm.com/download/win) si la commande `git` est inconnue. Fermez puis rouvrez une fenêtre si l'installeur le demande.
2. Décompressez `RAIW-windows.zip`.
3. Double-cliquez sur `installer.bat`. La fenêtre installe uv, Python 3.12 et le moteur dans `%LOCALAPPDATA%\RAIW`. Attendez le message de fin.
4. Double-cliquez sur `RAIW.bat`. Le navigateur s'ouvre sur http://127.0.0.1:8765/.

Cet installeur ne télécharge pas PyTorch CUDA. Le traitement SynthID n'y apparaît pas.

Pour arrêter, fermez la fenêtre noire titrée RAIW.

## 4. Installer sur une carte NVIDIA

Prenez `RAIW-windows-nvidia.zip`. Le déroulement est le même : `installer.bat`, puis `RAIW.bat`. L'installeur ajoute PyTorch CUDA et le profil qui régénère les pixels. Comptez plusieurs gigaoctets.

### PC Windows classique

`nvidia-smi` doit annoncer CUDA 12.8 ou plus récent. Un pilote plus ancien se met à jour depuis le site NVIDIA, puis on relance `installer.bat`. Les RTX 20, 30, 40 et 50 sont visées. Le toolkit CUDA séparé n'est pas nécessaire : le pilote de la carte suffit.

L'installeur pose PyTorch depuis l'index CUDA 12.8, puis le profil qwen-zimage. À la fin, une ligne JSON doit contenir `"cuda": true` et le nom de la carte. Si cette ligne dit le contraire, le pilote n'est pas vu : mettez-le à jour et relancez `installer.bat`.

### RTX Spark

Le RTX Spark est un Windows 11 sur ARM, puce GB10. Le même `installer.bat` le reconnaît.

1. Mettez Windows à jour, redémarrez, et installez le pilote NVIDIA prévu pour le RTX Spark. `nvidia-smi` doit annoncer CUDA 13.4 ou plus.
2. Décompressez `RAIW-windows-nvidia.zip`.
3. Double-cliquez sur `installer.bat`.
4. L'installeur pose le PyTorch natif `torch 2.14.0+cu134` et `torchvision 0.29.0+cu134`, depuis l'index NVIDIA `pypi.nvidia.com`. Le wheel CUDA 12.8 est un wheel x64 : il ne convient pas à ce PC, et l'installeur ne l'utilise pas quand il voit Windows ARM.
5. Le Python installé doit être ARM64. Si un `uv` x64 est déjà devant dans le PATH, la fenêtre s'arrête et le dit. Retirez ce `uv` du PATH, fermez la fenêtre, relancez `installer.bat`. L'installeur posera alors le `uv` ARM64.
6. À la fin, la fenêtre doit montrer `"cuda": true` et une version qui contient `2.14.0+cu134`.
7. Double-cliquez sur `RAIW.bat`.

Le haut de la page affiche le nom de la carte. Le traitement **SynthID** apparaît seulement dans ce cas. **Mettre à jour** conserve ce wheel ARM. Il ne le remplace pas par le wheel x64.

Le Spark partage sa mémoire avec le système, jusqu'à 128 Go selon le modèle. Le premier fichier SynthID télécharge les modèles, plusieurs dizaines de gigaoctets, dans `%LOCALAPPDATA%\RAIW\huggingface`. Prévoyez cette place libre avant de lancer.

## 5. Premier passage, image par image

Faites ce parcours sur une copie, avec une image que vous avez générée.

1. Ouvrez la page, ou l'application.
2. Déposez une seule image.
3. Choisissez **Identifier** et lancez. Le rapport s'affiche. Aucun fichier n'est écrit. Notez les signaux cités : métadonnées, marque visible, ou l'absence de signal lisible.
4. Revenez sur **Nettoyer**. Laissez le remplissage sur **MI-GAN** pour un premier essai.
5. Lancez. Le premier passage avec MI-GAN télécharge le modèle. La barre peut sembler immobile pendant ce téléchargement.
6. Lisez l'état sous le nom. **Traité** veut dire qu'un fichier a été écrit et que le contrôle local ne lit plus de signal. **Signal restant** veut dire qu'un fichier a été écrit et qu'un signal est encore nommé dans le détail.
7. Téléchargez le résultat, ou, sur Mac, cliquez sur **Zip des résultats**.
8. Passez le fichier obtenu dans **Identifier**. Comparez avec le premier rapport.

Ce second rapport dit ce que le moteur sait encore lire. Il ne dit pas que la photo a l'air naturelle, et il ne dit pas que le SynthID a quitté les pixels. Sur un Mac, les pixels SynthID sont encore là.

Sur une carte NVIDIA, après ce parcours, vous pouvez ajouter un passage **SynthID** sur une copie. Le premier fichier de ce mode télécharge un autre jeu de modèles, beaucoup plus lourd. Le résultat est une image régénérée, puis débarrassée de ses métadonnées. Le détail le rappelle : le programme ne peut pas relire le SynthID dans les pixels.

## 6. Déposer un lot

La zone indique **Déposez des images ou un zip, ou cliquez pour les choisir**.

- Glissez plusieurs fichiers, ou cliquez pour les choisir.
- Un dossier entier se dépose dans l'application Mac. La page web prend des fichiers et des zip.
- Un fichier `.zip` est ouvert. Les images qu'il contient rejoignent le lot. Les autres fichiers sont ignorés. Les dossiers `__MACOSX` aussi. Une archive protégée par un mot de passe est refusée.
- Formats acceptés : PNG, JPEG, WebP, HEIC, TIFF, AVIF, et les autres images du sélecteur.
- 40 images au maximum par lot, 80 Mo par image.
- **Retirer** enlève un fichier du lot avant le lancement. Le fichier sur le disque n'est pas touché.

La page travaille sur des copies. L'application écrit dans le dossier de sortie et ne modifie pas la source.

## 7. Choisir le traitement

| Traitement | Effet |
| --- | --- |
| **Nettoyer** | Marque visible connue, puis métadonnées d'IA, puis relecture. Choix coché au départ. |
| **Marques visibles** | Logo ou texte connu. |
| **Métadonnées** | C2PA, EXIF, XMP, IPTC, étiquettes AIGC. Les pixels ne changent pas. |
| **Identifier** | Rapport seul. |
| **SynthID** | Visible seulement si la carte NVIDIA est reconnue. Régénération, puis métadonnées. |

Une phrase sous les choix rappelle l'effet du traitement sélectionné. Le bouton du bas prend le nom de l'action : **Nettoyer**, **Retirer les marques**, **Retirer les métadonnées**, **Identifier** ou **Retirer SynthID**.

### Remplissage

**Nettoyer** et **Marques visibles** montrent le menu **Remplissage**. Il reconstruit la zone d'un logo retiré.

- **MI-GAN** est le choix de départ. Le modèle se télécharge au premier usage.
- **LaMa** est plus fidèle et demande environ 4,7 Go de mémoire.
- **OpenCV** ne télécharge rien. Le rendu est moins fidèle sur les textures.
- **Automatique** prend LaMa s'il est disponible, sinon MI-GAN, sinon OpenCV.

**Marques visibles** a aussi la case **Retirer aussi les métadonnées d'IA**. Elle est cochée au départ.

**Métadonnées** a la case **Conserver l'auteur, le titre et les champs ordinaires**. Cochée, elle garde ces champs. Décochée, le fichier ressort sans métadonnées.

**Nettoyer** retire toujours les métadonnées d'IA, y compris l'auteur et le titre s'ils portent une trace de générateur.

## 8. Lire le résultat

1. Cliquez sur le bouton d'action.
2. Le lot affiche une progression, `1 / 3` par exemple. Un seul traitement tourne à la fois.
3. Chaque image montre la source et, quand un fichier a été écrit, le résultat.
4. **Télécharger** enregistre une image. **Télécharger le lot** enregistre un zip de tous les résultats.

Les états :

- **Traité** : un fichier a été écrit, et le contrôle local ne lit plus de signal.
- **Signal restant** : un fichier a été écrit, et un signal est encore lu. Le détail le nomme.
- **Pas de marque visible** : le mode Marques visibles n'a rien trouvé. Aucun fichier n'est écrit dans ce mode.
- **Identifié** : le rapport s'affiche, sans fichier produit.
- **Échec** : le détail sous le nom explique l'erreur.
- **Annulé** : vous avez cliqué sur **Arrêter**.

**Arrêter** interrompt l'image en cours et laisse les suivantes de côté. Les images déjà terminées restent téléchargeables.

Après **Nettoyer**, une phrase du genre « Métadonnées d'IA retirées. Le contrôle local ne lit plus de signal. » veut dire que les traces que le moteur sait lire ont disparu du fichier. **Provenance inconnue** veut dire la même chose côté identification. Le moteur ne peut pas affirmer que la photo a l'air naturelle.

Après **SynthID**, la phrase rappelle que la régénération CUDA est terminée et que le programme ne peut pas relire le SynthID. Si le contrôle lit encore une métadonnée ou une marque, l'état reste **Signal restant**.

## 9. Le SynthID, en clair

Le SynthID est un filigrane dans les pixels. Le retirer régénère l'image. Cette régénération demande un GPU NVIDIA et le profil installé par `RAIW-windows-nvidia.zip`.

Sur un Mac, et avec le paquet Windows sans NVIDIA, cette étape n'est pas lancée. Un **Traité** de **Nettoyer** ne la remplace pas.

Le programme n'a pas de décodeur local. Il ne peut pas vous montrer « filigrane présent » puis « filigrane absent » dans les pixels. Il peut lancer la régénération prévue par le moteur, avec le profil Google, puis retirer les métadonnées.

Le premier fichier télécharge les modèles dans le dossier `huggingface` cité plus bas. Une carte avec 12 Go de mémoire est le cas confortable pour un PC classique. Une carte plus petite peut échouer faute de mémoire : le moteur décharge une partie du modèle, sans garantie. Sur le Spark, la mémoire unifiée est bien plus large. Le temps du premier fichier se compte en téléchargement, puis en calcul.

Nommer le vendeur Google lance le profil même quand le contrôle local n'a rien lu. C'est le comportement du moteur pour ce traitement. Réservez-le aux images que vous avez générées.

## 10. Mettre à jour le moteur

Le haut de la page affiche la version, par exemple `v0.78.0`, et un court numéro de commit. **Mettre à jour** interroge le dépôt du moteur, remplace la copie locale, et réinstalle les bibliothèques. Attendez la fin avant de lancer un lot. Un lot déjà en cours bloque la mise à jour.

Ce bouton ne télécharge pas une nouvelle version de l'application RAIW. Celle-ci se reprend sur la page des releases de disable-ia.

Sur un PC x64 avec le paquet NVIDIA, la mise à jour réinstalle PyTorch CUDA 12.8 après les bibliothèques, pour qu'un wheel CPU ne prenne pas sa place. Sur un RTX Spark, elle réinstalle `torch 2.14.0+cu134` et `torchvision 0.29.0+cu134` avant les bibliothèques, et elle fige ces versions pour que l'installation suivante ne les remplace pas.

## 11. Arrêter le service

- Paquet Mac : fermez la fenêtre du Terminal ouverte par `install.command`.
- Application Mac : le service lancé par **Service web** s'arrête avec l'application. Une fenêtre de Terminal lancée à part se ferme à part.
- Windows : fermez la fenêtre noire titrée RAIW.

La page ne répond plus ensuite. Relancez `install.command`, **Service web** ou `RAIW.bat` pour la rouvrir.

## 12. Ouvrir la page aux autres appareils du réseau

Par défaut, un téléphone ou un autre ordinateur ne peut pas joindre la page.

Sur Mac, depuis le dossier du dépôt :

```bash
scripts/serve.sh --lan
```

La commande affiche une adresse et un jeton, de la forme `http://192.168.x.x:8765/?token=…`. Ouvrez cette adresse exacte sur l'autre appareil, sur le même réseau. Sans le jeton, la page refuse l'accès. Le jeton change à chaque lancement. Les images déposées passent alors sur le Mac qui héberge le service.

## 13. Où vont les fichiers

Les images déposées dans la page sont des copies. Elles restent deux jours, puis elles sont effacées.

- Mac : `~/Library/Application Support/RAIW/web-jobs`
- Windows : `%LOCALAPPDATA%\RAIW\web-jobs`

Les modèles MI-GAN, LaMa, et les modèles de la régénération NVIDIA se rangent à côté, dans le dossier `huggingface`.

L'application Mac écrit les résultats dans le dossier choisi, `~/Pictures/RAIW` par défaut. Le moteur et Python restent dans `~/Library/Application Support/RAIW` sur Mac, et dans `%LOCALAPPDATA%\RAIW` sur Windows.

## 14. En cas de blocage

- La page ne s'ouvre pas. Le Terminal, ou la fenêtre RAIW, doit rester ouvert. L'adresse est http://127.0.0.1:8765/. Si une autre fenêtre utilise déjà ce port, fermez l'ancien service avant d'en lancer un nouveau.
- « Le moteur n'est pas installé ». Relancez `install.command` ou `installer.bat`, et attendez la fin. Il faut Git et une connexion pour le premier téléchargement.
- macOS refuse `install.command` ou RAIW.app. Clic droit, **Ouvrir**.
- Le premier **Nettoyer** avec MI-GAN ou LaMa télécharge un modèle. La barre avance peu pendant ce téléchargement.
- Un lot de plus de 40 images, ou un fichier de plus de 80 Mo, est refusé. Découpez le lot.
- **SynthID** n'apparaît pas. Le paquet doit être `RAIW-windows-nvidia.zip`, `installer.bat` doit s'être terminé avec `"cuda": true`, et la page doit avoir été rouverte avec `RAIW.bat`. Sur un Mac, la case reste masquée : c'est prévu.
- Sur le Spark, l'installeur parle d'un `uv` x64 ou d'un Python qui n'est pas ARM64. Retirez le `uv` x64 du PATH, supprimez le dossier `%LOCALAPPDATA%\RAIW\venv` si le message le demande, puis relancez `installer.bat`.
- Sur le Spark, le pilote annonce une CUDA inférieure à 13.4. Installez le pilote RTX Spark, redémarrez, relancez `installer.bat`.
- La régénération échoue faute de mémoire ou de place disque. Libérez plusieurs dizaines de gigaoctets pour les modèles, puis relancez une seule image.
- **Mettre à jour** semble ne rien faire. Attendez la fin du lot en cours. Le message « Déjà à jour » veut dire que la copie du moteur est déjà sur le dernier commit.

## 15. Recompiler l'application Mac

Depuis le dossier du dépôt, avec Xcode installé :

```bash
make test
make app
```

`make app` signe RAIW localement et le copie dans `~/Applications`. Fermez l'application avant cette copie si elle est ouverte. `make package` reconstruit les cinq archives dans `dist/`.
