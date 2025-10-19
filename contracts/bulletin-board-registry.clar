;; Bulletin Board Registry Contract
;; Track bulletin boards with location mapping, size specifications, and weather protection status

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-params (err u103))
(define-constant err-unauthorized (err u104))

;; Data Variables
(define-data-var board-id-nonce uint u0)
(define-data-var total-boards uint u0)

;; Data Maps
(define-map bulletin-boards uint {
  owner: principal,
  name: (string-ascii 100),
  location: {
    latitude: int,
    longitude: int,
    address: (string-ascii 200)
  },
  size: {
    width: uint,
    height: uint,
    capacity: uint
  },
  status: (string-ascii 20),
  weather-protected: bool,
  created-at: uint,
  updated-at: uint
})

(define-map board-owners principal (list 50 uint))
(define-map board-admins uint (list 10 principal))
(define-map location-index (string-ascii 200) (list 20 uint))

;; Public Functions

;; Register a new bulletin board
(define-public (register-board 
  (name (string-ascii 100))
  (latitude int)
  (longitude int)
  (address (string-ascii 200))
  (width uint)
  (height uint)
  (capacity uint)
  (weather-protected bool))
  (let ((board-id (+ (var-get board-id-nonce) u1)))
    (asserts! (> width u0) err-invalid-params)
    (asserts! (> height u0) err-invalid-params)
    (asserts! (> capacity u0) err-invalid-params)
    (asserts! (> (len name) u0) err-invalid-params)
    
    (map-set bulletin-boards board-id {
      owner: tx-sender,
      name: name,
      location: {
        latitude: latitude,
        longitude: longitude,
        address: address
      },
      size: {
        width: width,
        height: height,
        capacity: capacity
      },
      status: "active",
      weather-protected: weather-protected,
      created-at: stacks-block-height,
      updated-at: stacks-block-height
    })
    
    ;; Update owner's board list
    (let ((current-boards (default-to (list) (map-get? board-owners tx-sender))))
      (map-set board-owners tx-sender (unwrap! (as-max-len? (append current-boards board-id) u50) err-invalid-params)))
    
    ;; Update location index
    (let ((location-boards (default-to (list) (map-get? location-index address))))
      (map-set location-index address (unwrap! (as-max-len? (append location-boards board-id) u20) err-invalid-params)))
    
    (var-set board-id-nonce board-id)
    (var-set total-boards (+ (var-get total-boards) u1))
    
    (ok board-id)))

;; Update board status
(define-public (update-board-status (board-id uint) (new-status (string-ascii 20)))
  (let ((board-data (unwrap! (map-get? bulletin-boards board-id) err-not-found)))
    (asserts! (or (is-eq tx-sender (get owner board-data)) 
                  (is-some (index-of? (default-to (list) (map-get? board-admins board-id)) tx-sender))) err-unauthorized)
    
    (map-set bulletin-boards board-id (merge board-data {
      status: new-status,
      updated-at: stacks-block-height
    }))
    
    (ok true)))

;; Update weather protection status
(define-public (update-weather-protection (board-id uint) (protected bool))
  (let ((board-data (unwrap! (map-get? bulletin-boards board-id) err-not-found)))
    (asserts! (or (is-eq tx-sender (get owner board-data)) 
                  (is-some (index-of? (default-to (list) (map-get? board-admins board-id)) tx-sender))) err-unauthorized)
    
    (map-set bulletin-boards board-id (merge board-data {
      weather-protected: protected,
      updated-at: stacks-block-height
    }))
    
    (ok true)))

;; Add admin to board
(define-public (add-board-admin (board-id uint) (admin principal))
  (let ((board-data (unwrap! (map-get? bulletin-boards board-id) err-not-found)))
    (asserts! (is-eq tx-sender (get owner board-data)) err-unauthorized)
    
    (let ((current-admins (default-to (list) (map-get? board-admins board-id))))
      (asserts! (is-none (index-of? current-admins admin)) err-already-exists)
      
      (map-set board-admins board-id (unwrap! (as-max-len? (append current-admins admin) u10) err-invalid-params))
      
      (ok true))))

;; Remove admin from board
(define-public (remove-board-admin (board-id uint) (admin principal))
  (let ((board-data (unwrap! (map-get? bulletin-boards board-id) err-not-found)))
    (asserts! (is-eq tx-sender (get owner board-data)) err-unauthorized)
    
    (let ((current-admins (default-to (list) (map-get? board-admins board-id))))
      (asserts! (is-some (index-of? current-admins admin)) err-not-found)
      
      (map-set board-admins board-id (filter is-not-admin current-admins))
      
      (ok true))))

;; Transfer board ownership
(define-public (transfer-ownership (board-id uint) (new-owner principal))
  (let ((board-data (unwrap! (map-get? bulletin-boards board-id) err-not-found)))
    (asserts! (is-eq tx-sender (get owner board-data)) err-unauthorized)
    
    (map-set bulletin-boards board-id (merge board-data {
      owner: new-owner,
      updated-at: stacks-block-height
    }))
    
    ;; Update owner mappings
    (let ((old-owner-boards (default-to (list) (map-get? board-owners tx-sender)))
          (new-owner-boards (default-to (list) (map-get? board-owners new-owner))))
      (map-set board-owners tx-sender (filter is-not-board-id old-owner-boards))
      (map-set board-owners new-owner (unwrap! (as-max-len? (append new-owner-boards board-id) u50) err-invalid-params)))
    
    (ok true)))

;; Read-only Functions

;; Get board information
(define-read-only (get-board-info (board-id uint))
  (map-get? bulletin-boards board-id))

;; Get boards by owner
(define-read-only (get-boards-by-owner (owner principal))
  (map-get? board-owners owner))

;; Get boards by location
(define-read-only (get-boards-by-location (address (string-ascii 200)))
  (map-get? location-index address))

;; Get board admins
(define-read-only (get-board-admins (board-id uint))
  (map-get? board-admins board-id))

;; Get total boards count
(define-read-only (get-total-boards)
  (var-get total-boards))

;; Get next board ID
(define-read-only (get-next-board-id)
  (+ (var-get board-id-nonce) u1))

;; Check if user is board admin
(define-read-only (is-board-admin (board-id uint) (user principal))
  (is-some (index-of? (default-to (list) (map-get? board-admins board-id)) user)))

;; Private Functions

;; Helper function to filter admins
(define-private (is-not-admin (admin principal))
  (not (is-eq admin admin)))

;; Helper function to filter board IDs
(define-private (is-not-board-id (id uint))
  (not (is-eq id id)))

;; title: bulletin-board-registry
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

