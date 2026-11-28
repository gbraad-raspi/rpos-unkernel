# Deploying the page

The page and the compressed `rpos` image are static files. The default
deployment is GitHub Pages, built and published by
`.github/workflows/pages.yml` when you push to `main`.

## GitHub Pages

1. In the repository settings, set **Pages > Build and deployment > Source** to
   **GitHub Actions**.
2. Set **Pages > Custom domain** to `rpos.gbraad.nl`.
3. At your DNS provider, point `rpos.gbraad.nl` at the Pages host. GitHub shows
   the target when the custom domain is set. It is usually
   `<owner>.github.io` as a CNAME.
4. Push to `main`. The workflow builds the rootfs, the erofs image and the page,
   and deploys `.output/public`.

The image is close to a gigabyte. Pages allows a 1 GB site and 100 GB of
traffic per month. The ext4 image is larger and does not fit; the page uses
erofs.

## A Node server instead

The same page can run as a Node server with the ext4 image. It serves the page
and the image from one origin.

```sh
tools/build-web.sh
node .output/server/index.mjs
```

It listens on port 3000. The Docker file and the Caddy file here run it behind
`rpos.gbraad.nl` on a host of your own.

```sh
docker build -t rpos-web -f deploy/Dockerfile .
docker run -d --name rpos-web -p 127.0.0.1:3000:3000 rpos-web
caddy run --config deploy/Caddyfile
```
