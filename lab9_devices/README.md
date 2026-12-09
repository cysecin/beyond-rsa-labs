# Lab 9: what phones and laptops send first

When a browser or an app opens a secure connection, its first message (the TLS ClientHello) shows whether it offers
post-quantum key exchange without any setting, how big that message is, and what it does when a server insists on
post-quantum. This lab records that message from the Mac's browsers and tools, and from phones on the same Wi-Fi.

The listener and its scripts are in [`kit/`](kit/): a Mac with Node.js 22.20 or newer (OpenSSL 3.5), and phones on
the same network. Nothing is installed or changed on the phones, and nothing is sent anywhere.

## Run it

From `kit/`:

    bash run.sh check && bash run.sh cert && bash run.sh start
    bash clients-mac.sh
    # on each phone, open https://MAC-LAN-ADDRESS:PORT/ in each browser (ports in ports.csv)
    bash run.sh summary
    bash run.sh stop

The lab key stays in `kit/private/` on the Mac. Recordings land in `kit/results/`.
