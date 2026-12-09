// Lab 6 "notifications" service (Go): RabbitMQ queue notify (AMQPS) -> e-mail through the bank's Postfix relay
// (SMTP submission with STARTTLS), which relays it to the partner's mail server.
package main

import (
	"crypto/tls"
	"crypto/x509"
	"fmt"
	"log"
	"net/smtp"
	"os"
	"runtime"
	"time"

	amqp "github.com/rabbitmq/amqp091-go"
)

func main() {
	pem, err := os.ReadFile("/certs/ca.crt")
	if err != nil {
		log.Fatal(err)
	}
	roots := x509.NewCertPool()
	roots.AppendCertsFromPEM(pem)
	log.Printf("notifications: %s", runtime.Version())
	var conn *amqp.Connection
	for i := 0; i < 60; i++ {
		conn, err = amqp.DialTLS(os.Getenv("AMQP_URL"), &tls.Config{RootCAs: roots, ServerName: os.Getenv("RABBIT_HOST")})
		if err == nil {
			break
		}
		log.Printf("waiting for rabbitmq: %v", err)
		time.Sleep(3 * time.Second)
	}
	if err != nil {
		log.Fatal(err)
	}
	ch, err := conn.Channel()
	if err != nil {
		log.Fatal(err)
	}
	q, err := ch.QueueDeclare("notify", true, false, false, false, nil)
	if err != nil {
		log.Fatal(err)
	}
	msgs, err := ch.Consume(q.Name, "notifications", true, false, false, false, nil)
	if err != nil {
		log.Fatal(err)
	}
	for m := range msgs {
		if err := send(roots, string(m.Body)); err != nil {
			log.Printf("mail failed: %v", err)
		} else {
			log.Printf("mailed: %s", m.Body)
		}
	}
}

func send(roots *x509.CertPool, body string) error {
	host := os.Getenv("SMTP_HOST")
	c, err := smtp.Dial(host + ":587")
	if err != nil {
		return err
	}
	defer c.Close()
	if err := c.Hello("notifications.bank.test"); err != nil {
		return err
	}
	if ok, _ := c.Extension("STARTTLS"); ok {
		if err := c.StartTLS(&tls.Config{RootCAs: roots, ServerName: host}); err != nil {
			return err
		}
	}
	if err := c.Mail("noreply@bank.test"); err != nil {
		return err
	}
	if err := c.Rcpt("payments-desk@partner.test"); err != nil {
		return err
	}
	w, err := c.Data()
	if err != nil {
		return err
	}
	fmt.Fprintf(w, "From: noreply@bank.test\r\nTo: payments-desk@partner.test\r\nSubject: Payment notice\r\n\r\n%s\r\n", body)
	if err := w.Close(); err != nil {
		return err
	}
	return c.Quit()
}
