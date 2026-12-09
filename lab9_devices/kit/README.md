# CysecIn Lab 9 kit: what phones, Mac browsers and apps send first

A small listener records the first message (the TLS ClientHello) each browser or app sends when it opens a secure
connection: whether it offers post-quantum key exchange (X25519MLKEM768), whether it sends the post-quantum key up
front, how big the message is, and whether it offers ML-DSA signatures. It records this before any certificate check,
so a self-signed lab certificate is enough: browsers stop at a warning page, and the test is done by then. One port
per app (`ports.csv`), so every row names its own client. Some ports run a server that requires post-quantum key
exchange (server = pq-only).

    bash run.sh check      # node, firewall state (read only), free ports, disk
    bash run.sh cert       # the lab certificate, in private/ (never share private/)
    bash run.sh start      # the listener, in the background, ports from ports.csv
    bash run.sh status     # running?, listening ports, a self test over the LAN address
    bash clients-mac.sh    # the Mac's browsers and tools, one port each
    bash run.sh summary    # one line per connection
    bash run.sh stop       # stop it when the lab is done

Phones on the same Wi-Fi open `https://MAC-LAN-ADDRESS:PORT/` in each browser (ports 9461-9467 for the iPhone,
9471-9474 for the Pixel). Recordings: `results/hellos.csv` (one row per connection), `results/hellos.jsonl` (all
fields and the hello in hex), `results/listener.log`. `Get.java` is one HTTPS request with Java's default settings.
