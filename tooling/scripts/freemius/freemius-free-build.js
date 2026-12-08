#!/usr/bin/env node
// Managed by wordpress-plugin-boilerplate/tooling - fix there first, then run bin/sync-tooling.sh
//
// Uploads a development (alpha) build to Freemius and downloads the free zip Freemius makes
// from it, so the free build can be checked before it is ever released. Freemius keeps the
// upload as a pending version: nobody is offered it until someone releases it in the
// dashboard, so a development upload is safe (Alan, 2026-10-29).
//
// Only prerelease versions (X.Y.Z-alpha.N and the like) are accepted. A release version is
// uploaded by release.yml, never by a check, so a check can never stand in for a release.
//
// Env: FREEMIUS_DEV_ID, FREEMIUS_PUBLIC_KEY, FREEMIUS_SECRET_KEY, FREEMIUS_PLUGIN_ID,
//      PLUGIN_ZIP_PATH (premium zip), PLUGIN_VERSION, FREE_ZIP_PATH (where to write the free zip).
//      PREMIUM_ZIP_OUT (optional): also download the premium zip as Freemius serves it, which is
//      what Alan installs for the alpha sign-off, so its sha256 can be recorded.
//      FREEMIUS_TAG_ID (optional): fetch only. Upload nothing; download the zips of this existing
//      tag (PLUGIN_ZIP_PATH and PLUGIN_VERSION are then not needed).
// Prints the sha256 of each zip downloaded. Writes free_zip, premium_zip, free_sha256,
// premium_sha256 and tag_id to $GITHUB_OUTPUT when set.

const Freemius = require('freemius-node-sdk');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const env = (k) => {
    const v = process.env[k];
    if (!v) {
        console.error(`ERROR: ${k} is not set`);
        process.exit(1);
    }
    return v;
};
const devId = env('FREEMIUS_DEV_ID');
const publicKey = env('FREEMIUS_PUBLIC_KEY');
const secretKey = env('FREEMIUS_SECRET_KEY');
const pluginId = env('FREEMIUS_PLUGIN_ID');
const freeZip = path.resolve(env('FREE_ZIP_PATH'));
const premiumOut = process.env.PREMIUM_ZIP_OUT ? path.resolve(process.env.PREMIUM_ZIP_OUT) : '';
const fetchTag = process.env.FREEMIUS_TAG_ID || '';
const version = fetchTag ? '' : env('PLUGIN_VERSION');
const zipPath = fetchTag ? '' : path.resolve(env('PLUGIN_ZIP_PATH'));

if (fetchTag && !/^\d+$/.test(fetchTag)) {
    console.error(`ERROR: FREEMIUS_TAG_ID must be a numeric tag id, not ${fetchTag}`);
    process.exit(1);
}
if (!fetchTag && !/^\d+(\.\d+)+-[0-9A-Za-z.-]+$/.test(version)) {
    console.error(`ERROR: ${version} is not a prerelease version. This check uploads alpha builds only (X.Y.Z-alpha.N); releases go through release.yml.`);
    process.exit(1);
}
if (!fetchTag && !fs.existsSync(zipPath)) {
    console.error(`ERROR: premium zip not found: ${zipPath}`);
    process.exit(1);
}

const developer = new Freemius('developer', devId, publicKey, secretKey, false);
const out = (k, v) => process.env.GITHUB_OUTPUT && fs.appendFileSync(process.env.GITHUB_OUTPUT, `${k}=${v}\n`);

// The SDK never calls back on a non-2xx response: it logs "Error:Stats Code:..." and returns,
// so the process would exit 0 with no free zip (seen on DEE run 41614601044, a 400
// "Product version ... already exists"). Fail unless the download finished.
let finished = false;
process.on('exit', (code) => {
    if (!finished && code === 0) {
        console.error('ERROR: the Freemius upload or download did not succeed (see the "Error:" lines above).');
        if (!fetchTag) {
            console.error(`If Freemius says ${version} already exists, bump the alpha number (bump only N) and run the check again.`);
        }
        process.exitCode = 1;
    }
});

// Download one zip of a tag. Not through the SDK: its callback hands the body over as a
// string, which corrupted the premium zip (a valid 1.9 MB zip arrived as 3.5 MB of mangled
// bytes). A signed GET answers with a redirect to S3; follow it without the Authorization
// header, which S3 rejects.
const https = require('https');
const signedGet = (resource, cb) => {
    const date = new Date().toUTCString().replace('GMT', '+0000');
    const hex = crypto.createHmac('sha256', secretKey).update(`GET\n\n\n${date}\n${resource.split('?')[0]}`).digest('hex');
    const sig = Buffer.from(hex).toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
    https.get({ host: 'api.freemius.com', path: resource, headers: { Date: date, Authorization: `FS ${devId}:${publicKey}:${sig}` } }, cb)
        .on('error', (e) => { console.error(`ERROR: ${e.message}`); process.exit(1); });
};
const fetchBody = (res, file, kind, next, hops = 0) => {
    if ([301, 302, 303, 307, 308].includes(res.statusCode) && res.headers.location && hops < 5) {
        res.resume();
        https.get(res.headers.location, (r) => fetchBody(r, file, kind, next, hops + 1))
            .on('error', (e) => { console.error(`ERROR: ${e.message}`); process.exit(1); });
        return;
    }
    const chunks = [];
    res.on('data', (c) => chunks.push(c));
    res.on('end', () => {
        const body = Buffer.concat(chunks);
        if (res.statusCode !== 200 || body.length < 1000 || body.subarray(0, 2).toString() !== 'PK') {
            console.error(`ERROR: the ${kind} zip download failed (HTTP ${res.statusCode}, ${body.length} bytes): ${body.subarray(0, 300).toString()}`);
            process.exit(1);
        }
        fs.writeFileSync(file, body);
        const hash = crypto.createHash('sha256').update(body).digest('hex');
        console.log(`${kind} build written to ${file} (${body.length} bytes) sha256 ${hash}`);
        out(`${kind}_zip`, file);
        out(`${kind}_sha256`, hash);
        next();
    });
};
const download = (tagId, premium, file, next) => {
    const kind = premium ? 'premium' : 'free';
    const q = premium ? '?is_premium=true' : '';
    signedGet(`/v1/developers/${devId}/plugins/${pluginId}/tags/${tagId}.zip${q}`, (res) => fetchBody(res, file, kind, next));
};

const fetchZips = (tagId) => {
    out('tag_id', tagId);
    download(tagId, false, freeZip, () => {
        const done = () => {
            finished = true;
            if (!fetchTag) {
                console.log(`::notice::${version} is pending in Freemius (tag ${tagId}); it is not offered to anyone unless released.`);
            }
        };
        if (premiumOut) {
            download(tagId, true, premiumOut, done);
        } else {
            done();
        }
    });
};

if (fetchTag) {
    console.log(`Fetch only: downloading the zips of existing tag ${fetchTag}; nothing is uploaded`);
    fetchZips(fetchTag);
} else {
    console.log(`Uploading ${path.basename(zipPath)} (${version}) to Freemius plugin ${pluginId} as a pending version`);
    developer.Api(`plugins/${pluginId}/tags.json`, 'POST', { add_contributor: false }, { file: zipPath }, (response) => {
        let tag;
        try {
            tag = JSON.parse(response);
        } catch (e) {
            console.error('ERROR: unexpected Freemius response:', String(response).slice(0, 500));
            process.exit(1);
        }
        if (tag.error) {
            console.error('ERROR from Freemius:', JSON.stringify(tag.error));
            if (/exist/i.test(JSON.stringify(tag.error))) {
                console.error(`Freemius already has ${version}. Bump the alpha number (bump only N) and run the check again.`);
            }
            process.exit(1);
        }
        console.log(`Tag ${tag.id}: version ${tag.version}, release mode ${tag.release_mode}, has free: ${tag.has_free}`);
        if (tag.release_mode && tag.release_mode !== 'pending') {
            // Never expected for a fresh upload; say so loudly rather than carry on quietly.
            console.error(`ERROR: Freemius set release mode "${tag.release_mode}", not pending. Check the version in the dashboard now.`);
            process.exit(1);
        }
        if (!tag.has_free) {
            console.error('ERROR: Freemius generated no free version for this upload, so there is nothing to check.');
            process.exit(1);
        }
        fetchZips(tag.id);
    });
}
