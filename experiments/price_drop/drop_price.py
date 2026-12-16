"""Demo de la bajada de precio: cambia el precio de una tienda de un perfume.

Al guardar el perfume, Firestore dispara la Cloud Function onPerfumePriceDrop,
que avisa a quien lo tenga en su lista de deseos.

    python drop_price.py --perfume 4HK2tDa0aUpE0YQSC4YU --store Druni --price 49.95

Usa el Admin SDK con la cuenta de servicio de GOOGLE_APPLICATION_CREDENTIALS.
Escribe en la base de datos real: úsalo solo para la demo.
"""

import argparse

import firebase_admin
from firebase_admin import firestore


def main():
    parser = argparse.ArgumentParser(description="Cambia el precio de una tienda de un perfume.")
    parser.add_argument("--perfume", required=True, help="ID del documento en perfumes/")
    parser.add_argument("--store", required=True, help="storeName de la oferta (p. ej. Druni)")
    parser.add_argument("--price", required=True, type=float, help="precio nuevo en euros")
    args = parser.parse_args()

    if args.price <= 0:
        parser.error("--price tiene que ser mayor que 0")

    firebase_admin.initialize_app()
    db = firestore.client()
    ref = db.collection("perfumes").document(args.perfume)

    snap = ref.get()
    if not snap.exists:
        raise SystemExit(f"No existe perfumes/{args.perfume}")

    data = snap.to_dict()
    prices = data.get("prices") or []
    stores = [offer.get("storeName") for offer in prices]
    if args.store not in stores:
        raise SystemExit(f"{data.get('name')} no tiene oferta de {args.store}. Tiendas: {stores}")

    # prices es una lista dentro del documento: se reescribe entera con el
    # precio nuevo en la tienda elegida. Solo cambia el campo prices.
    for offer in prices:
        if offer.get("storeName") == args.store:
            old = offer.get("price")
            offer["price"] = args.price
            offer["inStock"] = True
    ref.update({"prices": prices})

    print(f"{data.get('name')} en {args.store}: {old} € -> {args.price} €")
    print("Si es el mejor precio y ha bajado, onPerfumePriceDrop avisará en unos segundos.")


if __name__ == "__main__":
    main()
