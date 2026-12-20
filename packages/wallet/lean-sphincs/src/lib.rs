//! A C interface over Symbolic Software's `leansphincs-rs`, unmodified, with its Standard profile.
//! One shared buffer: seed (32) | message (32) | public key (40) | signature (6772).
use leansphincs::{MESSAGE_LEN, PUBLIC_KEY_LEN, Profile, SIGNATURE_LEN, SigningKey, VerifyingKey};
const SIGNATURE_AT: usize = 64 + PUBLIC_KEY_LEN;
const BUFFER_LEN: usize = SIGNATURE_AT + SIGNATURE_LEN;
static mut IO: [u8; BUFFER_LEN] = [0; BUFFER_LEN];

fn io() -> &'static mut [u8; BUFFER_LEN] {
    // Single-threaded module: each call has the buffer to itself.
    unsafe { &mut *core::ptr::addr_of_mut!(IO) }
}

#[unsafe(no_mangle)]
pub extern "C" fn buffer() -> *const u8 {
    core::ptr::addr_of!(IO) as *const u8
}

#[unsafe(no_mangle)]
pub extern "C" fn buffer_len() -> u32 {
    BUFFER_LEN as u32
}

fn standard_key() -> SigningKey {
    let seed = io()[..32].try_into().unwrap();
    SigningKey::from_seed(seed, Profile::Standard)
}

// The leanSPHINCS verifier takes a 40-byte message: Slice's ERC-7913 adapter
// gives it the 32-byte message followed by eight zero bytes.
fn message() -> [u8; MESSAGE_LEN] {
    let mut message = [0; MESSAGE_LEN];
    message[..32].copy_from_slice(&io()[32..64]);
    message
}

#[unsafe(no_mangle)]
pub extern "C" fn ls_keygen() {
    let pk = standard_key().verifying_key();
    io()[64..SIGNATURE_AT].copy_from_slice(&pk.to_bytes());
}
#[unsafe(no_mangle)]
pub extern "C" fn ls_sign() -> u32 {
    match standard_key().sign(&message()) {
        Ok(signature) => {
            io()[SIGNATURE_AT..BUFFER_LEN].copy_from_slice(&signature);
            1
        }
        Err(_) => 0,
    }
}
#[unsafe(no_mangle)]
pub extern "C" fn ls_verify() -> u32 {
    let key = io()[64..SIGNATURE_AT].try_into().unwrap();
    let pk = VerifyingKey::from_bytes(key);
    let message = message();
    let signature = io()[SIGNATURE_AT..BUFFER_LEN].try_into().unwrap();
    pk.verify(&message, signature).is_ok() as u32
}

/// Overwrites the whole buffer.
#[unsafe(no_mangle)]
pub extern "C" fn clear() {
    for b in io().iter_mut() {
        unsafe { core::ptr::write_volatile(b, 0) }
    }
}
