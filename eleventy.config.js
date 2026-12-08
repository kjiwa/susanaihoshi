import Image from "@11ty/eleventy-img";

const FONTS = "node_modules/@fontsource-variable/newsreader/files";
const COLUMN_SIZES = "(min-width: 62rem) 40rem, 92vw";

async function picture(photo, sizes) {
  const metadata = await Image(`src/images/${photo.src}`, {
    widths: [480, 960, 1600],
    formats: ["webp", "jpeg"],
    outputDir: "_site/img/",
    urlPath: "img/",
    fixOrientation: true,
  });
  const html = Image.generateHTML(metadata, {
    alt: photo.alt,
    sizes,
    loading: "lazy",
    decoding: "async",
  });
  return { html, largest: metadata.jpeg.at(-1).url };
}

async function figure(photo, className = "", sizes = COLUMN_SIZES) {
  const { html, largest } = await picture(photo, sizes);
  const credit = photo.credit ? `<span class="credit">${photo.credit}</span>` : "";
  const caption =
    photo.caption || credit ? `<figcaption>${photo.caption ?? ""}${credit}</figcaption>` : "";
  return `<figure class="${className}"><a href="${largest}">${html}</a>${caption}</figure>`;
}

async function gallery(photos, className = "") {
  const figures = await Promise.all(
    photos.map((photo) => figure(photo, "", "(min-width: 38rem) 20rem, 92vw")),
  );
  return `<div class="gallery ${className}">${figures.join("")}</div>`;
}

export default function (config) {
  config.addPassthroughCopy("src/css");
  config.addPassthroughCopy("src/js");
  config.addPassthroughCopy({ "src/Gazette review.pdf": "Gazette review.pdf" });
  config.addPassthroughCopy({ "src/images/tornCoverSmall.jpg": "img/cover.jpg" });
  config.addPassthroughCopy({
    [`${FONTS}/newsreader-latin-opsz-normal.woff2`]: "fonts/newsreader.woff2",
    [`${FONTS}/newsreader-latin-opsz-italic.woff2`]: "fonts/newsreader-italic.woff2",
  });
  config.addAsyncShortcode("figure", figure);
  config.addAsyncShortcode("gallery", gallery);

  return {
    dir: { input: "src", output: "_site" },
    htmlTemplateEngine: "njk",
  };
}
