use std::ffi::{CStr, CString, c_char, c_void};
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};
use std::num::NonZeroU32;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::ptr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use idevice::dvt::{
    location_simulation::LocationSimulationClient, remote_server::RemoteServerClient,
};
use idevice::remote_pairing::{
    PairableHost, PairableHostInfo, PeerDevice, RemotePairingClient, RpPairingFile,
    RpPairingSocket, connect_tls_psk_tunnel_native, errors::RemotePairingError,
};
use idevice::rsd::RsdHandshake;
use idevice::{RsdService, tcp};
#[cfg(target_vendor = "apple")]
use tokio::net::TcpSocket;
use tokio::net::{TcpListener, TcpStream};
use tokio::sync::Notify;
use tokio::time::{Instant, sleep, timeout};

const DEFAULT_HOST_NAME: &str = "Roam Control";
const DEFAULT_HOST_MODEL: &str = "Mac17,7";
const CANCELLED_ERROR: &str = "Pairing was cancelled.";
const LOCATION_CANCELLED_ERROR: &str = "The location session was stopped.";
const SESSION_TIMEOUT: Duration = Duration::from_secs(15);
const LOCATION_POLL_INTERVAL: Duration = Duration::from_millis(200);
const LOCATION_REFRESH_INTERVAL: Duration = Duration::from_secs(4);
const DEFAULT_PROBE_TIMEOUT_MS: u32 = 3_000;

pub type ReadyCallback = Option<
    extern "C" fn(
        context: *mut c_void,
        service_identifier: *const c_char,
        port: u16,
        txt_keys: *const *const c_char,
        txt_values: *const *const c_char,
        txt_count: usize,
    ),
>;

pub type PinCallback = Option<extern "C" fn(context: *mut c_void, pin: *const c_char)>;

#[repr(C)]
pub struct RemotePairingSession {
    cancelled: Arc<AtomicBool>,
}

#[repr(C)]
pub struct LocationSession {
    cancelled: Arc<AtomicBool>,
    coordinates: Arc<Mutex<LocationCoordinates>>,
    coordinate_notify: Arc<Notify>,
}

#[derive(Clone, Copy, Debug, PartialEq)]
struct LocationCoordinates {
    latitude: f64,
    longitude: f64,
}

impl LocationCoordinates {
    fn validated(latitude: f64, longitude: f64) -> Result<Self, String> {
        if latitude.is_finite()
            && longitude.is_finite()
            && (-90.0..=90.0).contains(&latitude)
            && (-180.0..=180.0).contains(&longitude)
        {
            Ok(Self {
                latitude,
                longitude,
            })
        } else {
            Err("That location is outside the valid coordinate range.".to_string())
        }
    }
}

#[repr(C)]
pub struct RemotePairingResult {
    pub error_message: *mut c_char,
    pub device_name: *mut c_char,
    pub device_model: *mut c_char,
    pub device_udid: *mut c_char,
    pub pairing_record: *mut u8,
    pub pairing_record_length: usize,
    pub host_alt_irk: *mut u8,
    pub host_alt_irk_length: usize,
}

#[repr(C)]
pub struct LocationResult {
    pub error_message: *mut c_char,
}

pub type LocationStartedCallback = Option<extern "C" fn(context: *mut c_void)>;

impl RemotePairingResult {
    fn empty() -> Self {
        Self {
            error_message: ptr::null_mut(),
            device_name: ptr::null_mut(),
            device_model: ptr::null_mut(),
            device_udid: ptr::null_mut(),
            pairing_record: ptr::null_mut(),
            pairing_record_length: 0,
            host_alt_irk: ptr::null_mut(),
            host_alt_irk_length: 0,
        }
    }
}

struct CallbackSet {
    ready: ReadyCallback,
    pin: PinCallback,
    context: *mut c_void,
}

unsafe impl Send for CallbackSet {}

struct CompletedPairing {
    device_name: String,
    device_model: String,
    device_udid: String,
    pairing_record: Vec<u8>,
    host_alt_irk: Vec<u8>,
}

#[unsafe(no_mangle)]
pub extern "C" fn rc_remote_pairing_session_create() -> *mut RemotePairingSession {
    Box::into_raw(Box::new(RemotePairingSession {
        cancelled: Arc::new(AtomicBool::new(false)),
    }))
}

/// Cancels an active remote pairing session.
///
/// # Safety
/// `session` must be null or a valid pointer returned by `rc_remote_pairing_session_create`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rc_remote_pairing_session_cancel(session: *mut RemotePairingSession) {
    if let Some(session) = unsafe { session.as_ref() } {
        session.cancelled.store(true, Ordering::Release);
    }
}

/// Runs a remote pairing session synchronously until completion, failure, or cancellation.
///
/// # Safety
/// `session` and `result` must be valid non-null pointers, and any non-null C string pointers
/// must be valid null-terminated UTF-8 strings for the duration of the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rc_remote_pairing_session_run(
    session: *mut RemotePairingSession,
    host_name: *const c_char,
    host_model: *const c_char,
    ready_callback: ReadyCallback,
    pin_callback: PinCallback,
    context: *mut c_void,
    result: *mut RemotePairingResult,
) -> i32 {
    if session.is_null() || result.is_null() {
        return 2;
    }

    unsafe { *result = RemotePairingResult::empty() };

    let session = unsafe { &*session };
    session.cancelled.store(false, Ordering::Release);

    let host_name = unsafe { optional_c_string(host_name, DEFAULT_HOST_NAME) };
    let host_model = unsafe { optional_c_string(host_model, DEFAULT_HOST_MODEL) };
    let callbacks = CallbackSet {
        ready: ready_callback,
        pin: pin_callback,
        context,
    };
    let cancellation = Arc::clone(&session.cancelled);

    let execution = catch_unwind(AssertUnwindSafe(|| {
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()
            .map_err(|_| "Roam Control could not start its pairing engine.".to_string())?;

        runtime.block_on(run_pairing(host_name, host_model, callbacks, cancellation))
    }));

    match execution {
        Ok(Ok(completed)) => {
            unsafe { write_success(&mut *result, completed) };
            0
        }
        Ok(Err(message)) => {
            unsafe { (*result).error_message = owned_c_string(message) };
            1
        }
        Err(_) => {
            unsafe {
                (*result).error_message =
                    owned_c_string("The pairing engine stopped unexpectedly.");
            }
            1
        }
    }
}

/// Frees buffers owned by a `RemotePairingResult`.
///
/// # Safety
/// `result` must be null or a valid pointer populated by `rc_remote_pairing_session_run`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rc_remote_pairing_result_destroy(result: *mut RemotePairingResult) {
    let Some(result) = (unsafe { result.as_mut() }) else {
        return;
    };

    for value in [
        result.error_message,
        result.device_name,
        result.device_model,
        result.device_udid,
    ] {
        if !value.is_null() {
            unsafe { drop(CString::from_raw(value)) };
        }
    }

    unsafe {
        destroy_byte_buffer(result.pairing_record, result.pairing_record_length);
        destroy_byte_buffer(result.host_alt_irk, result.host_alt_irk_length);
    }
    *result = RemotePairingResult::empty();
}

/// Destroys a `RemotePairingSession`.
///
/// # Safety
/// `session` must be null or a valid pointer returned by `rc_remote_pairing_session_create`
/// that is no longer in use.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rc_remote_pairing_session_destroy(session: *mut RemotePairingSession) {
    if !session.is_null() {
        unsafe { drop(Box::from_raw(session)) };
    }
}

/// Returns 1 when an mDNS remote-pairing announcement belongs to the device
/// represented by this pairing record, and 0 for a non-match or malformed data.
/// The full pair-verify handshake remains the final identity check.
///
/// # Safety
/// `pairing_record` must point to `pairing_record_length` readable bytes, and
/// `service_identifier` and `auth_tag` must be valid null-terminated C strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rc_pairing_record_matches_service(
    pairing_record: *const u8,
    pairing_record_length: usize,
    service_identifier: *const c_char,
    auth_tag: *const c_char,
) -> i32 {
    if pairing_record.is_null()
        || pairing_record_length == 0
        || service_identifier.is_null()
        || auth_tag.is_null()
    {
        return 0;
    }

    let execution = catch_unwind(AssertUnwindSafe(|| {
        let pairing_record =
            unsafe { std::slice::from_raw_parts(pairing_record, pairing_record_length) };
        let Ok(pairing_file) = RpPairingFile::from_bytes(pairing_record) else {
            return false;
        };
        let Some(alt_irk) = pairing_file.alt_irk() else {
            return false;
        };
        let Ok(service_identifier) = (unsafe { CStr::from_ptr(service_identifier) }).to_str()
        else {
            return false;
        };
        let Ok(auth_tag) = (unsafe { CStr::from_ptr(auth_tag) }).to_str() else {
            return false;
        };

        PeerDevice::validate_auth_tag(alt_irk, service_identifier.trim(), auth_tag.trim())
    }));

    matches!(execution, Ok(true)) as i32
}

/// Probes whether `peer_address:port` is reachable over TCP using the same
/// local tunnel interface-bound socket logic as active location sessions.
/// Returns 1 if reachable within `timeout_ms`, or 0 otherwise.
///
/// # Safety
/// `peer_address` must be null or a valid null-terminated C string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rc_probe_peer_tcp(
    peer_address: *const c_char,
    port: u16,
    timeout_ms: u32,
) -> i32 {
    if peer_address.is_null() || port == 0 {
        return 0;
    }

    let execution = catch_unwind(AssertUnwindSafe(|| {
        let Ok(raw_address) = (unsafe { CStr::from_ptr(peer_address) }).to_str() else {
            return false;
        };
        let Ok(peer_ip) = raw_address.trim().parse::<IpAddr>() else {
            return false;
        };

        let effective_timeout = Duration::from_millis(if timeout_ms == 0 {
            DEFAULT_PROBE_TIMEOUT_MS as u64
        } else {
            timeout_ms as u64
        });

        let Ok(runtime) = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
        else {
            return false;
        };

        runtime.block_on(async {
            matches!(
                timeout(
                    effective_timeout,
                    connect_peer_tcp(SocketAddr::new(peer_ip, port))
                )
                .await,
                Ok(Ok(_stream))
            )
        })
    }));

    matches!(execution, Ok(true)) as i32
}

/// Non-destructively verifies whether `peer_address:port` accepts `pairing_record` via
/// `attempt_pair_verify` + `validate_pairing` without starting RSD/DVT or location simulation.
///
/// Return codes:
/// - `0`: Verified — TCP reachable and the iPhone accepted the saved pairing record.
/// - `1`: Unreachable or transient socket/handshake timeout (tunnel/network issue).
/// - `2`: Pairing rejected by iOS (`PairVerifyFailed` — e.g. Trusted Computers cleared in Settings).
/// - `3`: Malformed or non-matching local pairing record.
///
/// # Safety
/// Pointer arguments must be null or valid for their respective byte lengths / C strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rc_verify_peer_pairing(
    pairing_record: *const u8,
    pairing_record_length: usize,
    peer_address: *const c_char,
    port: u16,
    service_identifier: *const c_char,
    auth_tag: *const c_char,
    timeout_ms: u32,
) -> i32 {
    if pairing_record.is_null()
        || pairing_record_length == 0
        || service_identifier.is_null()
        || auth_tag.is_null()
    {
        return 3;
    }
    if peer_address.is_null() || port == 0 {
        return 1;
    }

    let execution = catch_unwind(AssertUnwindSafe(|| {
        let pairing_slice =
            unsafe { std::slice::from_raw_parts(pairing_record, pairing_record_length) };
        let Ok(mut pairing_file) = RpPairingFile::from_bytes(pairing_slice) else {
            return 3;
        };
        let Some(alt_irk) = pairing_file.alt_irk() else {
            return 3;
        };
        let Ok(service_identifier) = (unsafe { CStr::from_ptr(service_identifier) }).to_str()
        else {
            return 3;
        };
        let Ok(auth_tag) = (unsafe { CStr::from_ptr(auth_tag) }).to_str() else {
            return 3;
        };
        if !PeerDevice::validate_auth_tag(alt_irk, service_identifier.trim(), auth_tag.trim()) {
            return 3;
        }

        let Ok(raw_address) = (unsafe { CStr::from_ptr(peer_address) }).to_str() else {
            return 1;
        };
        let Ok(peer_ip) = raw_address.trim().parse::<IpAddr>() else {
            return 1;
        };

        let effective_timeout = Duration::from_millis(if timeout_ms == 0 {
            5_000
        } else {
            timeout_ms as u64
        });

        let Ok(runtime) = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
        else {
            return 1;
        };

        runtime.block_on(async {
            let Ok(Ok(stream)) = timeout(
                effective_timeout,
                connect_peer_tcp(SocketAddr::new(peer_ip, port)),
            )
            .await
            else {
                return 1;
            };

            let socket = RpPairingSocket::new(stream);
            let mut remote_pairing = RemotePairingClient::new(socket, DEFAULT_HOST_NAME);
            let Ok(Ok(_)) = timeout(effective_timeout, remote_pairing.attempt_pair_verify()).await
            else {
                return 1;
            };

            match timeout(
                effective_timeout,
                remote_pairing.validate_pairing(&mut pairing_file),
            )
            .await
            {
                Ok(Ok(())) => 0,
                Ok(Err(idevice::IdeviceError::RemotePairing(
                    RemotePairingError::PairVerifyFailed,
                ))) => 2,
                _ => 1,
            }
        })
    }));

    execution.unwrap_or(1)
}

#[unsafe(no_mangle)]
pub extern "C" fn rc_location_session_create() -> *mut LocationSession {
    Box::into_raw(Box::new(LocationSession {
        cancelled: Arc::new(AtomicBool::new(false)),
        coordinates: Arc::new(Mutex::new(LocationCoordinates {
            latitude: 0.0,
            longitude: 0.0,
        })),
        coordinate_notify: Arc::new(Notify::new()),
    }))
}

/// Requests cancellation of an active location simulation session.
///
/// # Safety
/// `session` must be null or a valid pointer returned by `rc_location_session_create`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rc_location_session_cancel(session: *mut LocationSession) {
    if let Some(session) = unsafe { session.as_ref() } {
        session.cancelled.store(true, Ordering::Release);
        session.coordinate_notify.notify_one();
    }
}

/// Updates the target coordinates of an active location simulation session and wakes the loop.
///
/// # Safety
/// `session` must be null or a valid pointer returned by `rc_location_session_create`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rc_location_session_update(
    session: *mut LocationSession,
    latitude: f64,
    longitude: f64,
) -> i32 {
    let Some(session) = (unsafe { session.as_ref() }) else {
        return 2;
    };
    let Ok(coordinates) = LocationCoordinates::validated(latitude, longitude) else {
        return 1;
    };
    {
        let Ok(mut current) = session.coordinates.lock() else {
            return 2;
        };
        *current = coordinates;
    }
    session.coordinate_notify.notify_one();
    0
}

/// Runs a location simulation session synchronously until stopped or an error occurs.
///
/// # Safety
/// `session`, `pairing_record`, and `result` must be valid non-null pointers (`pairing_record`
/// pointing to `pairing_record_length` readable bytes), and any non-null C strings must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rc_location_session_run(
    session: *mut LocationSession,
    pairing_record: *const u8,
    pairing_record_length: usize,
    peer_address: *const c_char,
    remote_pairing_port: u16,
    service_identifier: *const c_char,
    auth_tag: *const c_char,
    latitude: f64,
    longitude: f64,
    started_callback: LocationStartedCallback,
    context: *mut c_void,
    result: *mut LocationResult,
) -> i32 {
    if session.is_null()
        || result.is_null()
        || pairing_record.is_null()
        || pairing_record_length == 0
    {
        return 2;
    }

    unsafe {
        (*result).error_message = ptr::null_mut();
    }

    let session = unsafe { &*session };
    session.cancelled.store(false, Ordering::Release);
    let pairing_record =
        unsafe { std::slice::from_raw_parts(pairing_record, pairing_record_length).to_vec() };
    let peer_address = unsafe { optional_c_string(peer_address, "10.7.0.1") };
    let service_identifier = unsafe { optional_c_string(service_identifier, "") };
    let auth_tag = unsafe { optional_c_string(auth_tag, "") };
    let cancellation = Arc::clone(&session.cancelled);
    let coordinates = Arc::clone(&session.coordinates);
    let coordinate_notify = Arc::clone(&session.coordinate_notify);
    if let Ok(mut current) = coordinates.lock() {
        *current = LocationCoordinates {
            latitude,
            longitude,
        };
    }
    let callback_context = context as usize;

    let execution = catch_unwind(AssertUnwindSafe(|| {
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(3)
            .enable_all()
            .build()
            .map_err(|_| "Roam Control could not start its device session.".to_string())?;

        runtime.block_on(run_location_session(
            pairing_record,
            peer_address,
            remote_pairing_port,
            service_identifier,
            auth_tag,
            coordinates,
            coordinate_notify,
            started_callback,
            callback_context,
            cancellation,
        ))
    }));

    match execution {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => {
            unsafe { (*result).error_message = owned_c_string(message) };
            1
        }
        Err(_) => {
            unsafe {
                (*result).error_message =
                    owned_c_string("The location session stopped unexpectedly.");
            }
            1
        }
    }
}

/// Frees buffers owned by a `LocationResult`.
///
/// # Safety
/// `result` must be null or a valid pointer populated by `rc_location_session_run`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rc_location_result_destroy(result: *mut LocationResult) {
    let Some(result) = (unsafe { result.as_mut() }) else {
        return;
    };
    if !result.error_message.is_null() {
        unsafe { drop(CString::from_raw(result.error_message)) };
    }
    result.error_message = ptr::null_mut();
}

/// Destroys a `LocationSession`.
///
/// # Safety
/// `session` must be null or a valid pointer returned by `rc_location_session_create`
/// that is no longer in use.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rc_location_session_destroy(session: *mut LocationSession) {
    if !session.is_null() {
        unsafe { drop(Box::from_raw(session)) };
    }
}

fn bind_dual_stack_pairing_listener() -> Result<TcpListener, String> {
    if let Ok(socket) = socket2::Socket::new(
        socket2::Domain::IPV6,
        socket2::Type::STREAM,
        Some(socket2::Protocol::TCP),
    ) {
        let _ = socket.set_only_v6(false);
        let _ = socket.set_reuse_address(true);
        let _ = socket.set_nonblocking(true);
        let addr = SocketAddr::new(Ipv6Addr::UNSPECIFIED.into(), 0);
        if socket.bind(&addr.into()).is_ok() && socket.listen(16).is_ok() {
            let std_listener: std::net::TcpListener = socket.into();
            if let Ok(listener) = TcpListener::from_std(std_listener) {
                return Ok(listener);
            }
        }
    }

    let std_listener = std::net::TcpListener::bind(SocketAddr::new(Ipv4Addr::UNSPECIFIED.into(), 0))
        .map_err(|_| "Roam Control could not open a local pairing connection.".to_string())?;
    std_listener
        .set_nonblocking(true)
        .map_err(|_| "Roam Control could not open a local pairing connection.".to_string())?;
    TcpListener::from_std(std_listener)
        .map_err(|_| "Roam Control could not open a local pairing connection.".to_string())
}

async fn run_pairing(
    host_name: String,
    host_model: String,
    callbacks: CallbackSet,
    cancellation: Arc<AtomicBool>,
) -> Result<CompletedPairing, String> {
    if cancellation.load(Ordering::Acquire) {
        return Err(CANCELLED_ERROR.to_string());
    }

    let listener = bind_dual_stack_pairing_listener()?;
    let port = listener
        .local_addr()
        .map_err(|_| "Roam Control could not determine its pairing port.".to_string())?
        .port();

    let mut pairing_record = RpPairingFile::generate(&host_name);
    let host_info = PairableHostInfo::generate(&host_name, &host_model);
    let host_alt_irk = host_info.alt_irk.to_vec();
    let service_identifier = pairing_record.identifier.clone();

    publish_ready_callback(&callbacks, &service_identifier, port, &host_info);

    let pin_callback = callbacks.pin;
    let callback_context = callbacks.context as usize;

    let peer = loop {
        let (stream, _) = tokio::select! {
            accepted = listener.accept() => {
                accepted.map_err(|_| "The iPhone could not connect to Roam Control.".to_string())?
            }
            _ = wait_for_cancellation(Arc::clone(&cancellation)) => {
                return Err(CANCELLED_ERROR.to_string());
            }
        };

        let pin_presented = Arc::new(AtomicBool::new(false));
        let pin_presented_flag = Arc::clone(&pin_presented);
        let socket = RpPairingSocket::new_device(stream);
        let mut pairable_host = PairableHost::new(socket, host_info.clone());

        let attempt = tokio::select! {
            outcome = pairable_host.accept(&mut pairing_record, move |pin| async move {
                pin_presented_flag.store(true, Ordering::Release);
                if let Some(callback) = pin_callback
                    && let Ok(pin) = CString::new(pin)
                {
                    callback(callback_context as *mut c_void, pin.as_ptr());
                }
            }) => outcome,
            _ = wait_for_cancellation(Arc::clone(&cancellation)) => {
                return Err(CANCELLED_ERROR.to_string());
            }
        };

        match attempt {
            Ok(peer) => break peer,
            Err(error) => {
                if !pin_presented.load(Ordering::Acquire) && !cancellation.load(Ordering::Acquire) {
                    // Absorb preflight/probe connections (such as pair-verify probes or sockets
                    // closed while iOS prompts for the device passcode) and keep listening.
                    continue;
                }
                return Err(friendly_pairing_error(&error.to_string()));
            }
        }
    };

    Ok(CompletedPairing {
        device_name: peer.name,
        device_model: peer.model,
        device_udid: peer.remotepairing_udid,
        pairing_record: pairing_record.to_bytes(),
        host_alt_irk,
    })
}

#[allow(clippy::too_many_arguments)]
async fn run_location_session(
    pairing_record_bytes: Vec<u8>,
    peer_address: String,
    remote_pairing_port: u16,
    service_identifier: String,
    auth_tag: String,
    coordinates: Arc<Mutex<LocationCoordinates>>,
    coordinate_notify: Arc<Notify>,
    started_callback: LocationStartedCallback,
    callback_context: usize,
    cancellation: Arc<AtomicBool>,
) -> Result<(), String> {
    let applied_coordinates = current_coordinates(&coordinates)?;
    if remote_pairing_port == 0 || service_identifier.is_empty() || auth_tag.is_empty() {
        return Err("Roam Control could not identify this iPhone's pairing service.".to_string());
    }

    let mut pairing_file = RpPairingFile::from_bytes(&pairing_record_bytes)
        .map_err(|_| "The saved pairing record could not be read.".to_string())?;
    let alt_irk = pairing_file
        .alt_irk()
        .ok_or_else(|| "The saved pairing record is missing its device identity.".to_string())?;
    if !PeerDevice::validate_auth_tag(alt_irk, &service_identifier, &auth_tag) {
        return Err("The discovered device did not match the paired iPhone.".to_string());
    }
    check_location_cancellation(&cancellation)?;

    let peer_ip: IpAddr = peer_address
        .parse()
        .map_err(|_| "The local device tunnel returned an invalid device address.".to_string())?;
    let pairing_address = SocketAddr::new(peer_ip, remote_pairing_port);
    let stream = timeout(SESSION_TIMEOUT, connect_peer_tcp(pairing_address))
        .await
        .map_err(|_| {
            "The local device tunnel did not make the iPhone connection available in time.".to_string()
        })?
        .map_err(|_| "Roam Control could not reach the iPhone through the local device tunnel.".to_string())?;

    let socket = RpPairingSocket::new(stream);
    let mut remote_pairing = RemotePairingClient::new(socket, DEFAULT_HOST_NAME);
    timeout(SESSION_TIMEOUT, remote_pairing.attempt_pair_verify())
        .await
        .map_err(|_| "The paired iPhone did not respond in time.".to_string())?
        .map_err(|_| "The iPhone rejected the saved pairing session.".to_string())?;
    timeout(
        SESSION_TIMEOUT,
        remote_pairing.validate_pairing(&mut pairing_file),
    )
    .await
    .map_err(|_| "Pairing verification took too long.".to_string())?
    .map_err(|error| match error {
        idevice::IdeviceError::RemotePairing(RemotePairingError::PairVerifyFailed) => {
            "The saved pairing is no longer valid. Reset Device Setup and pair again.".to_string()
        }
        _ => "Roam Control could not reach the iPhone through the local device tunnel.".to_string(),
    })?;
    check_location_cancellation(&cancellation)?;

    let tunnel_port = timeout(SESSION_TIMEOUT, remote_pairing.create_tcp_listener())
        .await
        .map_err(|_| "The iPhone did not create its secure tunnel in time.".to_string())?
        .map_err(|_| "The iPhone could not create its secure tunnel.".to_string())?;
    let tunnel_stream = timeout(
        SESSION_TIMEOUT,
        connect_peer_tcp(SocketAddr::new(peer_ip, tunnel_port)),
    )
    .await
    .map_err(|_| "The local device tunnel did not open the secure tunnel in time.".to_string())?
    .map_err(|_| "Roam Control could not open the secure device tunnel.".to_string())?;
    let tunnel = timeout(
        SESSION_TIMEOUT,
        connect_tls_psk_tunnel_native(tunnel_stream, remote_pairing.encryption_key()),
    )
    .await
    .map_err(|_| "The encrypted device tunnel took too long to start.".to_string())?
    .map_err(|_| "Roam Control could not secure the device tunnel.".to_string())?;

    let client_ip: IpAddr = tunnel
        .info
        .client_address
        .parse()
        .map_err(|_| "The iPhone returned an invalid tunnel address.".to_string())?;
    let server_ip: IpAddr = tunnel
        .info
        .server_address
        .parse()
        .map_err(|_| "The iPhone returned an invalid service address.".to_string())?;
    let rsd_port = tunnel.info.server_rsd_port;
    let adapter = tcp::adapter::Adapter::new(Box::new(tunnel.into_inner()), client_ip, server_ip);
    let mut handle = adapter.to_async_handle();

    let rsd_stream = timeout(SESSION_TIMEOUT, handle.connect(rsd_port))
        .await
        .map_err(|_| "The iPhone's service directory took too long to respond.".to_string())?
        .map_err(|_| "Roam Control could not open the iPhone's service directory.".to_string())?;
    let mut handshake = timeout(SESSION_TIMEOUT, RsdHandshake::new(rsd_stream))
        .await
        .map_err(|_| "The iPhone's service handshake took too long.".to_string())?
        .map_err(|_| "Roam Control could not complete the iPhone service handshake.".to_string())?;
    let mut dvt = timeout(
        SESSION_TIMEOUT,
        RemoteServerClient::connect_rsd(&mut handle, &mut handshake),
    )
    .await
    .map_err(|_| "The location service took too long to open.".to_string())?
    .map_err(|_| "The iPhone did not make its location service available.".to_string())?;
    timeout(SESSION_TIMEOUT, dvt.read_message(0))
        .await
        .map_err(|_| "The location service did not become ready in time.".to_string())?
        .map_err(|_| "The iPhone's location service did not become ready.".to_string())?;
    let mut location = timeout(SESSION_TIMEOUT, LocationSimulationClient::new(&mut dvt))
        .await
        .map_err(|_| "The location controls took too long to open.".to_string())?
        .map_err(|_| "Roam Control could not open the iPhone's location controls.".to_string())?;

    check_location_cancellation(&cancellation)?;
    timeout(
        SESSION_TIMEOUT,
        location.set(applied_coordinates.latitude, applied_coordinates.longitude),
    )
    .await
    .map_err(|_| "The iPhone did not accept the selected location.".to_string())?
    .map_err(|_| "The iPhone did not accept the selected location.".to_string())?;
    if let Some(callback) = started_callback {
        callback(callback_context as *mut c_void);
    }

    match drive_location_updates(
        applied_coordinates,
        &coordinates,
        &coordinate_notify,
        &cancellation,
        LOCATION_POLL_INTERVAL,
        LOCATION_REFRESH_INTERVAL,
        &mut location,
    )
    .await
    {
        Ok(()) => await_location_clear(location.clear(), SESSION_TIMEOUT).await,
        Err(LocationUpdateError::InvalidCoordinates(message)) => {
            let _ = await_location_clear(location.clear(), SESSION_TIMEOUT).await;
            Err(message)
        }
        Err(LocationUpdateError::ApplyFailed) => {
            Err("The iPhone ended the active location session.".to_string())
        }
    }
}

async fn await_location_clear<E>(
    operation: impl std::future::Future<Output = Result<(), E>>,
    deadline: Duration,
) -> Result<(), String> {
    timeout(deadline, operation)
        .await
        .map_err(|_| {
            "The iPhone did not confirm stopping location simulation in time.".to_string()
        })?
        .map_err(|_| "Roam Control could not confirm stopping location simulation.".to_string())
}

fn current_coordinates(
    coordinates: &Arc<Mutex<LocationCoordinates>>,
) -> Result<LocationCoordinates, String> {
    let current = coordinates
        .lock()
        .map_err(|_| "Roam Control could not update the active location.".to_string())?;
    LocationCoordinates::validated(current.latitude, current.longitude)
}

#[derive(Debug, PartialEq, Eq)]
enum LocationUpdateError {
    InvalidCoordinates(String),
    ApplyFailed,
}

trait LocationSink {
    fn set_location(
        &mut self,
        coordinates: LocationCoordinates,
    ) -> impl std::future::Future<Output = Result<(), ()>>;
}

impl<R: idevice::ReadWrite> LocationSink for LocationSimulationClient<'_, R> {
    async fn set_location(&mut self, coordinates: LocationCoordinates) -> Result<(), ()> {
        timeout(
            SESSION_TIMEOUT,
            self.set(coordinates.latitude, coordinates.longitude),
        )
        .await
        .map_err(|_| ())?
        .map_err(|_| ())
    }
}

async fn drive_location_updates<S: LocationSink>(
    mut applied_coordinates: LocationCoordinates,
    coordinates: &Arc<Mutex<LocationCoordinates>>,
    coordinate_notify: &Notify,
    cancellation: &AtomicBool,
    poll_interval: Duration,
    refresh_interval: Duration,
    sink: &mut S,
) -> Result<(), LocationUpdateError> {
    let mut last_refresh = Instant::now();
    while !cancellation.load(Ordering::Acquire) {
        let latest_coordinates =
            current_coordinates(coordinates).map_err(LocationUpdateError::InvalidCoordinates)?;
        if latest_coordinates != applied_coordinates || last_refresh.elapsed() >= refresh_interval {
            sink.set_location(latest_coordinates)
                .await
                .map_err(|_| LocationUpdateError::ApplyFailed)?;
            applied_coordinates = latest_coordinates;
            last_refresh = Instant::now();
            continue;
        }

        tokio::select! {
            _ = coordinate_notify.notified() => {}
            _ = sleep(poll_interval) => {}
        }
    }
    Ok(())
}

#[derive(Clone, Debug, PartialEq, Eq)]
struct InterfaceAddressEntry {
    name: String,
    index: u32,
    is_up: bool,
    is_point_to_point: bool,
    addr: Option<IpAddr>,
    netmask: Option<IpAddr>,
    dst_addr: Option<IpAddr>,
}

fn is_tunnel_interface_name(name: &str) -> bool {
    name.starts_with("utun")
}

fn is_ipv6_link_local(addr: Ipv6Addr) -> bool {
    let segments = addr.segments();
    (segments[0] & 0xffc0) == 0xfe80
}

fn ipv4_prefix_len(mask: Ipv4Addr) -> Option<u8> {
    let bits = u32::from(mask);
    let leading = bits.leading_ones() as u8;
    if leading == 0 || bits.trailing_zeros() + bits.leading_ones() != 32 {
        return None;
    }
    Some(leading)
}

fn ipv6_prefix_len(mask: Ipv6Addr) -> Option<u8> {
    let bits = u128::from(mask);
    let leading = bits.leading_ones() as u8;
    if leading == 0 || bits.trailing_zeros() + bits.leading_ones() != 128 {
        return None;
    }
    Some(leading)
}

fn ipv4_in_subnet(addr: Ipv4Addr, netmask: Ipv4Addr, peer: Ipv4Addr) -> Option<u8> {
    let prefix_len = ipv4_prefix_len(netmask)?;
    if prefix_len < 8 {
        return None;
    }
    let mask = u32::from(netmask);
    if (u32::from(addr) & mask) == (u32::from(peer) & mask) {
        Some(prefix_len)
    } else {
        None
    }
}

fn ipv6_in_subnet(addr: Ipv6Addr, netmask: Ipv6Addr, peer: Ipv6Addr) -> Option<u8> {
    let prefix_len = ipv6_prefix_len(netmask)?;
    if prefix_len < 16 {
        return None;
    }
    let mask = u128::from(netmask);
    if (u128::from(addr) & mask) == (u128::from(peer) & mask) {
        Some(prefix_len)
    } else {
        None
    }
}

fn tunnel_match_score(entry: &InterfaceAddressEntry, peer_ip: IpAddr) -> Option<(u8, u8, u8)> {
    if !entry.is_up || entry.index == 0 || !is_tunnel_interface_name(&entry.name) {
        return None;
    }

    let addr = entry.addr.filter(|ip| !ip.is_unspecified());
    let dst_addr = entry.dst_addr.filter(|ip| !ip.is_unspecified());

    if entry.is_point_to_point && dst_addr == Some(peer_ip) && addr != Some(peer_ip) {
        return Some((4, 128, 1));
    }

    if addr == Some(peer_ip) || (entry.is_point_to_point && dst_addr == Some(peer_ip)) {
        return Some((3, 128, 1));
    }

    match (addr, peer_ip) {
        (Some(IpAddr::V4(local)), IpAddr::V4(peer)) => {
            if let Some(IpAddr::V4(mask)) = entry.netmask {
                if let Some(prefix_len) = ipv4_in_subnet(local, mask, peer) {
                    return Some((2, prefix_len, 1));
                }
                if entry.is_point_to_point && mask == Ipv4Addr::BROADCAST {
                    if local.octets()[..3] == peer.octets()[..3] {
                        return Some((2, 24, 0));
                    }
                    if local.octets()[..2] == peer.octets()[..2] {
                        return Some((2, 16, 0));
                    }
                }
            } else if entry.is_point_to_point {
                if local.octets()[..3] == peer.octets()[..3] {
                    return Some((2, 24, 0));
                }
                if local.octets()[..2] == peer.octets()[..2] {
                    return Some((2, 16, 0));
                }
            }
            None
        }
        (Some(IpAddr::V6(local)), IpAddr::V6(peer)) => {
            if is_ipv6_link_local(local) && !is_ipv6_link_local(peer) {
                return None;
            }
            if let Some(IpAddr::V6(mask)) = entry.netmask {
                if let Some(prefix_len) = ipv6_in_subnet(local, mask, peer) {
                    return Some((2, prefix_len, 1));
                }
                if entry.is_point_to_point
                    && mask == Ipv6Addr::from(u128::MAX)
                    && local.segments()[..4] == peer.segments()[..4]
                {
                    return Some((2, 64, 0));
                }
            } else if entry.is_point_to_point && local.segments()[..4] == peer.segments()[..4] {
                return Some((2, 64, 0));
            }
            None
        }
        _ => None,
    }
}

fn select_tunnel_interface_index(
    entries: &[InterfaceAddressEntry],
    peer_ip: IpAddr,
) -> Option<NonZeroU32> {
    entries
        .iter()
        .filter_map(|entry| {
            let index = NonZeroU32::new(entry.index)?;
            let score = tunnel_match_score(entry, peer_ip)?;
            Some((score, index))
        })
        .max_by_key(|(score, _)| *score)
        .map(|(_, index)| index)
}

fn proxy_vif_priority(ip: Ipv4Addr) -> u8 {
    let octets = ip.octets();
    // Benchmark/proxy VIF blocks used by Surge (198.18.0.0/15), sing-box (172.18.x.x),
    // Loon, and Shadowrocket (198.18.x.x / 240.x.x.x / 192.168.x.x).
    if octets[0] == 198 && (octets[1] == 18 || octets[1] == 19) {
        3
    } else if (octets[0] == 172 && (16..=31).contains(&octets[1])) || octets[0] >= 240 {
        2
    } else {
        1
    }
}

fn select_fallback_ipv4_utun_indices(
    entries: &[InterfaceAddressEntry],
    excluding: Option<NonZeroU32>,
) -> Vec<NonZeroU32> {
    let mut candidates: Vec<(u8, u32, NonZeroU32)> = entries
        .iter()
        .filter_map(|entry| {
            if !entry.is_up || entry.index == 0 || !is_tunnel_interface_name(&entry.name) {
                return None;
            }
            let index = NonZeroU32::new(entry.index)?;
            if Some(index) == excluding {
                return None;
            }
            let Some(IpAddr::V4(v4)) = entry.addr else {
                return None;
            };
            if v4.is_unspecified() || v4.is_loopback() || v4.is_multicast() {
                return None;
            }
            Some((proxy_vif_priority(v4), entry.index, index))
        })
        .collect();

    candidates.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| b.1.cmp(&a.1)));
    candidates.dedup_by_key(|(_, _, idx)| *idx);
    candidates.into_iter().map(|(_, _, idx)| idx).collect()
}

#[cfg(target_vendor = "apple")]
struct IfAddrsGuard(*mut libc::ifaddrs);

#[cfg(target_vendor = "apple")]
impl Drop for IfAddrsGuard {
    fn drop(&mut self) {
        if !self.0.is_null() {
            unsafe { libc::freeifaddrs(self.0) };
        }
    }
}

#[cfg(target_vendor = "apple")]
unsafe fn sockaddr_to_ip(sa: *const libc::sockaddr) -> Option<IpAddr> {
    if sa.is_null() {
        return None;
    }
    let family = unsafe { (*sa).sa_family } as i32;
    let sa_len = unsafe { (*sa).sa_len } as usize;
    match family {
        libc::AF_INET => {
            if sa_len != 0 && sa_len < std::mem::size_of::<libc::sockaddr_in>() {
                return None;
            }
            let sin = unsafe { ptr::read_unaligned(sa.cast::<libc::sockaddr_in>()) };
            Some(IpAddr::V4(Ipv4Addr::from(
                sin.sin_addr.s_addr.to_ne_bytes(),
            )))
        }
        libc::AF_INET6 => {
            if sa_len != 0 && sa_len < std::mem::size_of::<libc::sockaddr_in6>() {
                return None;
            }
            let sin6 = unsafe { ptr::read_unaligned(sa.cast::<libc::sockaddr_in6>()) };
            let mut octets = sin6.sin6_addr.s6_addr;
            if octets[0] == 0xfe && (octets[1] & 0xc0) == 0x80 {
                octets[2] = 0;
                octets[3] = 0;
            }
            Some(IpAddr::V6(Ipv6Addr::from(octets)))
        }
        _ => None,
    }
}

#[cfg(target_vendor = "apple")]
unsafe fn netmask_to_ip(sa: *const libc::sockaddr, addr: Option<IpAddr>) -> Option<IpAddr> {
    if sa.is_null() {
        return None;
    }
    let family = unsafe { (*sa).sa_family } as i32;
    let sa_len = unsafe { (*sa).sa_len } as usize;
    match addr {
        Some(IpAddr::V4(_)) if family == libc::AF_INET || family == libc::AF_UNSPEC => {
            let offset = std::mem::offset_of!(libc::sockaddr_in, sin_addr);
            let total = offset + 4;
            let copy_len = if sa_len == 0 {
                total
            } else {
                sa_len.min(total)
            };
            if copy_len <= offset {
                return None;
            }
            let mut buf = [0u8; 8];
            unsafe {
                ptr::copy_nonoverlapping(sa.cast::<u8>(), buf.as_mut_ptr(), copy_len);
            }
            Some(IpAddr::V4(Ipv4Addr::new(
                buf[offset],
                buf[offset + 1],
                buf[offset + 2],
                buf[offset + 3],
            )))
        }
        Some(IpAddr::V6(_)) if family == libc::AF_INET6 || family == libc::AF_UNSPEC => {
            let offset = std::mem::offset_of!(libc::sockaddr_in6, sin6_addr);
            let total = offset + 16;
            let copy_len = if sa_len == 0 {
                total
            } else {
                sa_len.min(total)
            };
            if copy_len <= offset {
                return None;
            }
            let mut buf = [0u8; 24];
            unsafe {
                ptr::copy_nonoverlapping(sa.cast::<u8>(), buf.as_mut_ptr(), copy_len);
            }
            let mut octets = [0u8; 16];
            octets.copy_from_slice(&buf[offset..total]);
            Some(IpAddr::V6(Ipv6Addr::from(octets)))
        }
        _ => None,
    }
}

#[cfg(target_vendor = "apple")]
fn enumerate_darwin_interfaces() -> Vec<InterfaceAddressEntry> {
    let mut addrs: *mut libc::ifaddrs = ptr::null_mut();
    if unsafe { libc::getifaddrs(&mut addrs) } != 0 || addrs.is_null() {
        return Vec::new();
    }
    let guard = IfAddrsGuard(addrs);
    let mut entries = Vec::new();
    let mut cursor = guard.0;
    while !cursor.is_null() {
        let ifa = unsafe { &*cursor };
        if !ifa.ifa_name.is_null()
            && let Ok(name) = unsafe { CStr::from_ptr(ifa.ifa_name) }.to_str()
        {
            let index = unsafe { libc::if_nametoindex(ifa.ifa_name) };
            let is_up = (ifa.ifa_flags as i32 & libc::IFF_UP) != 0;
            let is_point_to_point = (ifa.ifa_flags as i32 & libc::IFF_POINTOPOINT) != 0;
            let addr = unsafe { sockaddr_to_ip(ifa.ifa_addr) };
            let netmask = unsafe { netmask_to_ip(ifa.ifa_netmask, addr) };
            let dst_addr = if is_point_to_point {
                unsafe { sockaddr_to_ip(ifa.ifa_dstaddr) }
            } else {
                None
            };
            entries.push(InterfaceAddressEntry {
                name: name.to_string(),
                index,
                is_up,
                is_point_to_point,
                addr,
                netmask,
                dst_addr,
            });
        }
        cursor = ifa.ifa_next;
    }
    entries
}

#[cfg(target_vendor = "apple")]
async fn connect_bound_tcp(
    address: SocketAddr,
    interface_index: NonZeroU32,
) -> std::io::Result<TcpStream> {
    let socket = match address {
        SocketAddr::V4(_) => TcpSocket::new_v4()?,
        SocketAddr::V6(_) => TcpSocket::new_v6()?,
    };
    match address {
        SocketAddr::V4(_) => {
            socket2::SockRef::from(&socket).bind_device_by_index_v4(Some(interface_index))?;
        }
        SocketAddr::V6(_) => {
            socket2::SockRef::from(&socket).bind_device_by_index_v6(Some(interface_index))?;
        }
    }
    socket.connect(address).await
}

async fn connect_peer_tcp(address: SocketAddr) -> std::io::Result<TcpStream> {
    #[cfg(target_vendor = "apple")]
    {
        let entries = enumerate_darwin_interfaces();
        let primary = select_tunnel_interface_index(&entries, address.ip());
        let fallbacks = if address.is_ipv4() {
            select_fallback_ipv4_utun_indices(&entries, primary)
        } else {
            Vec::new()
        };

        let mut last_error: Option<std::io::Error> = None;
        let step_budget = Duration::from_millis(650);

        if let Some(interface_index) = primary {
            match timeout(step_budget, connect_bound_tcp(address, interface_index)).await {
                Ok(Ok(stream)) => return Ok(stream),
                Ok(Err(err)) => last_error = Some(err),
                Err(_) => {
                    last_error = Some(std::io::Error::new(
                        std::io::ErrorKind::TimedOut,
                        "primary utun connect timed out",
                    ));
                }
            }
        }

        if fallbacks.is_empty() {
            return match TcpStream::connect(address).await {
                Ok(stream) => Ok(stream),
                Err(err) => Err(last_error.unwrap_or(err)),
            };
        }

        match timeout(step_budget, TcpStream::connect(address)).await {
            Ok(Ok(stream)) => return Ok(stream),
            Ok(Err(err)) => last_error = Some(err),
            Err(_) => {
                last_error = Some(std::io::Error::new(
                    std::io::ErrorKind::TimedOut,
                    "system-routed connect timed out",
                ));
            }
        }

        for fallback_index in fallbacks {
            match timeout(step_budget, connect_bound_tcp(address, fallback_index)).await {
                Ok(Ok(stream)) => return Ok(stream),
                Ok(Err(err)) => last_error = Some(err),
                Err(_) => {}
            }
        }

        Err(last_error.unwrap_or_else(|| {
            std::io::Error::new(std::io::ErrorKind::TimedOut, "peer connect timed out")
        }))
    }

    #[cfg(not(target_vendor = "apple"))]
    {
        TcpStream::connect(address).await
    }
}

fn check_location_cancellation(cancelled: &Arc<AtomicBool>) -> Result<(), String> {
    if cancelled.load(Ordering::Acquire) {
        Err(LOCATION_CANCELLED_ERROR.to_string())
    } else {
        Ok(())
    }
}

async fn wait_for_cancellation(cancelled: Arc<AtomicBool>) {
    while !cancelled.load(Ordering::Acquire) {
        sleep(Duration::from_millis(150)).await;
    }
}

fn publish_ready_callback(
    callbacks: &CallbackSet,
    service_identifier: &str,
    port: u16,
    host_info: &PairableHostInfo,
) {
    let Some(callback) = callbacks.ready else {
        return;
    };
    let Ok(service_identifier) = CString::new(service_identifier) else {
        return;
    };

    let records = host_info.mdns_txt_records(service_identifier.to_str().unwrap_or_default());
    let keys: Vec<CString> = records
        .iter()
        .filter_map(|(key, _)| CString::new(key.as_str()).ok())
        .collect();
    let values: Vec<CString> = records
        .iter()
        .filter_map(|(_, value)| CString::new(value.as_str()).ok())
        .collect();

    if keys.len() != records.len() || values.len() != records.len() {
        return;
    }

    let key_pointers: Vec<*const c_char> = keys.iter().map(|value| value.as_ptr()).collect();
    let value_pointers: Vec<*const c_char> = values.iter().map(|value| value.as_ptr()).collect();

    callback(
        callbacks.context,
        service_identifier.as_ptr(),
        port,
        key_pointers.as_ptr(),
        value_pointers.as_ptr(),
        records.len(),
    );
}

fn friendly_pairing_error(raw: &str) -> String {
    let lowercased = raw.to_lowercase();
    if lowercased.contains("srp") || lowercased.contains("auth") {
        "The code was not accepted. Start pairing again and enter the new code.".to_string()
    } else if lowercased.contains("connection")
        || lowercased.contains("broken pipe")
        || lowercased.contains("unexpected eof")
    {
        "The iPhone ended the pairing connection. Start pairing again when you are ready."
            .to_string()
    } else {
        "The iPhone could not finish pairing. Please try again.".to_string()
    }
}

unsafe fn optional_c_string(value: *const c_char, fallback: &str) -> String {
    if value.is_null() {
        return fallback.to_string();
    }

    unsafe { CStr::from_ptr(value) }
        .to_str()
        .ok()
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .unwrap_or(fallback)
        .to_string()
}

unsafe fn write_success(result: &mut RemotePairingResult, completed: CompletedPairing) {
    result.device_name = owned_c_string(completed.device_name);
    result.device_model = owned_c_string(completed.device_model);
    result.device_udid = owned_c_string(completed.device_udid);

    let (pairing_record, pairing_record_length) = owned_byte_buffer(completed.pairing_record);
    result.pairing_record = pairing_record;
    result.pairing_record_length = pairing_record_length;

    let (host_alt_irk, host_alt_irk_length) = owned_byte_buffer(completed.host_alt_irk);
    result.host_alt_irk = host_alt_irk;
    result.host_alt_irk_length = host_alt_irk_length;
}

fn owned_c_string(value: impl Into<Vec<u8>>) -> *mut c_char {
    CString::new(value).unwrap_or_default().into_raw()
}

fn owned_byte_buffer(value: Vec<u8>) -> (*mut u8, usize) {
    let mut value = value.into_boxed_slice();
    let length = value.len();
    let pointer = value.as_mut_ptr();
    std::mem::forget(value);
    (pointer, length)
}

unsafe fn destroy_byte_buffer(pointer: *mut u8, length: usize) {
    if !pointer.is_null() && length > 0 {
        unsafe { ptr::write_bytes(pointer, 0, length) };
        let slice = ptr::slice_from_raw_parts_mut(pointer, length);
        unsafe { drop(Box::from_raw(slice)) };
    }
}

#[cfg(test)]
mod restoration_tests {
    use super::*;

    #[tokio::test]
    async fn clear_success_is_acknowledged() {
        assert!(
            await_location_clear(
                std::future::ready(Ok::<(), ()>(())),
                Duration::from_millis(10)
            )
            .await
            .is_ok()
        );
    }

    #[tokio::test]
    async fn clear_error_is_not_success() {
        assert_eq!(
            await_location_clear(
                std::future::ready(Err::<(), ()>(())),
                Duration::from_millis(10)
            )
            .await
            .unwrap_err(),
            "Roam Control could not confirm stopping location simulation."
        );
    }

    #[tokio::test]
    async fn clear_has_a_deadline() {
        assert_eq!(
            await_location_clear(
                std::future::pending::<Result<(), ()>>(),
                Duration::from_millis(1)
            )
            .await
            .unwrap_err(),
            "The iPhone did not confirm stopping location simulation in time."
        );
    }
}

#[cfg(test)]
mod interface_binding_tests {
    use super::*;
    use std::net::TcpListener as StdTcpListener;

    fn make_entry(
        name: &str,
        index: u32,
        is_up: bool,
        is_point_to_point: bool,
        addr: Option<&str>,
        netmask: Option<&str>,
        dst_addr: Option<&str>,
    ) -> InterfaceAddressEntry {
        InterfaceAddressEntry {
            name: name.to_string(),
            index,
            is_up,
            is_point_to_point,
            addr: addr.map(|s| s.parse().unwrap()),
            netmask: netmask.map(|s| s.parse().unwrap()),
            dst_addr: dst_addr.map(|s| s.parse().unwrap()),
        }
    }

    #[test]
    fn selects_exact_point_to_point_destination_over_subnet_match() {
        let peer: IpAddr = "10.7.0.1".parse().unwrap();
        let entries = vec![
            make_entry(
                "utun3",
                12,
                true,
                true,
                Some("10.7.0.2"),
                Some("255.255.255.0"),
                Some("10.7.0.2"),
            ),
            make_entry(
                "utun4",
                15,
                true,
                true,
                Some("10.7.0.2"),
                Some("255.255.255.0"),
                Some("10.7.0.1"),
            ),
        ];

        assert_eq!(
            select_tunnel_interface_index(&entries, peer),
            NonZeroU32::new(15)
        );
    }

    #[test]
    fn selects_self_peer_utun_address_match() {
        let peer: IpAddr = "10.7.0.1".parse().unwrap();
        let entries = vec![
            make_entry(
                "utun2",
                10,
                true,
                true,
                Some("198.18.0.1"),
                Some("255.254.0.0"),
                Some("198.18.0.1"),
            ),
            make_entry(
                "utun4",
                14,
                true,
                true,
                Some("10.7.0.1"),
                Some("255.255.255.255"),
                Some("10.7.0.1"),
            ),
        ];

        assert_eq!(
            select_tunnel_interface_index(&entries, peer),
            NonZeroU32::new(14)
        );
    }

    #[test]
    fn prefers_local_tunnel_slash24_over_personal_vpn_slash8() {
        let peer: IpAddr = "10.7.0.1".parse().unwrap();
        let entries = vec![
            make_entry(
                "utun5",
                20,
                true,
                true,
                Some("10.0.0.2"),
                Some("255.0.0.0"),
                Some("10.0.0.2"),
            ),
            make_entry(
                "utun4",
                14,
                true,
                true,
                Some("10.7.0.0"),
                Some("255.255.255.0"),
                Some("10.7.0.0"),
            ),
        ];

        assert_eq!(
            select_tunnel_interface_index(&entries, peer),
            NonZeroU32::new(14)
        );
    }

    #[test]
    fn matches_darwin_slash32_or_maskless_utun_in_same_slash24() {
        let peer: IpAddr = "10.7.0.1".parse().unwrap();
        let entries_slash32 = vec![
            make_entry(
                "utun5",
                20,
                true,
                true,
                Some("10.0.0.2"),
                Some("255.0.0.0"),
                Some("10.0.0.2"),
            ),
            make_entry(
                "utun4",
                14,
                true,
                true,
                Some("10.7.0.0"),
                Some("255.255.255.255"),
                Some("10.7.0.0"),
            ),
        ];
        assert_eq!(
            select_tunnel_interface_index(&entries_slash32, peer),
            NonZeroU32::new(14)
        );

        let entries_maskless = vec![make_entry(
            "utun6",
            18,
            true,
            true,
            Some("10.7.0.2"),
            None,
            None,
        )];
        assert_eq!(
            select_tunnel_interface_index(&entries_maskless, peer),
            NonZeroU32::new(18)
        );

        let entries_slash32_10_7_1 = vec![
            make_entry(
                "utun5",
                20,
                true,
                true,
                Some("10.0.0.2"),
                Some("255.0.0.0"),
                Some("10.0.0.2"),
            ),
            make_entry(
                "utun4",
                14,
                true,
                true,
                Some("10.7.1.1"),
                Some("255.255.255.255"),
                Some("10.7.1.1"),
            ),
        ];
        assert_eq!(
            select_tunnel_interface_index(&entries_slash32_10_7_1, peer),
            NonZeroU32::new(14)
        );
    }

    #[test]
    fn ignores_non_utun_down_catchall_and_unrelated_vpns() {
        let peer: IpAddr = "10.7.0.1".parse().unwrap();
        let entries = vec![
            make_entry(
                "en0",
                4,
                true,
                false,
                Some("10.7.0.1"),
                Some("255.255.255.0"),
                None,
            ),
            make_entry(
                "lo0",
                1,
                true,
                false,
                Some("127.0.0.1"),
                Some("255.0.0.0"),
                None,
            ),
            make_entry(
                "utun4",
                14,
                false,
                true,
                Some("10.7.0.1"),
                Some("255.255.255.0"),
                Some("10.7.0.1"),
            ),
            make_entry(
                "utun5",
                15,
                true,
                true,
                Some("10.7.0.2"),
                Some("0.0.0.0"),
                None,
            ),
            make_entry(
                "utun6",
                16,
                true,
                true,
                Some("10.7.0.2"),
                Some("128.0.0.0"),
                None,
            ),
            make_entry(
                "utun7",
                17,
                true,
                true,
                Some("100.87.90.78"),
                Some("255.255.255.255"),
                Some("100.87.90.78"),
            ),
            make_entry(
                "utun8",
                18,
                true,
                true,
                Some("198.18.0.1"),
                Some("255.254.0.0"),
                Some("198.18.0.1"),
            ),
            make_entry(
                "utun9",
                0,
                true,
                true,
                Some("10.7.0.1"),
                Some("255.255.255.0"),
                Some("10.7.0.1"),
            ),
        ];

        assert_eq!(select_tunnel_interface_index(&entries, peer), None);
    }

    #[test]
    fn supports_ipv6_utun_longest_prefix_and_skips_link_local_for_global_peer() {
        let peer: IpAddr = "fd00:10:7::1".parse().unwrap();
        let entries = vec![
            make_entry(
                "utun1",
                11,
                true,
                true,
                Some("fe80::1"),
                Some("ffff:ffff:ffff:ffff::"),
                None,
            ),
            make_entry(
                "utun2",
                12,
                true,
                true,
                Some("fd00:10:7:1::2"),
                Some("ffff:ffff:ffff::"),
                None,
            ),
            make_entry(
                "utun3",
                13,
                true,
                true,
                Some("fd00:10:7::2"),
                Some("ffff:ffff:ffff:ffff::"),
                None,
            ),
        ];

        assert_eq!(
            select_tunnel_interface_index(&entries, peer),
            NonZeroU32::new(13)
        );
    }

    #[test]
    fn prefix_len_rejects_non_contiguous_and_zero_masks() {
        assert_eq!(ipv4_prefix_len(Ipv4Addr::new(0, 0, 0, 0)), None);
        assert_eq!(ipv4_prefix_len(Ipv4Addr::new(255, 0, 255, 0)), None);
        assert_eq!(ipv4_prefix_len(Ipv4Addr::new(255, 255, 255, 0)), Some(24));
        assert_eq!(ipv4_prefix_len(Ipv4Addr::new(255, 255, 255, 255)), Some(32));
        assert_eq!(
            ipv6_prefix_len("ffff:ffff:ffff:ffff::".parse().unwrap()),
            Some(64)
        );
        assert_eq!(ipv6_prefix_len("::".parse().unwrap()), None);
    }

    #[cfg(target_vendor = "apple")]
    #[test]
    fn darwin_enumeration_succeeds_and_does_not_bind_loopback() {
        let entries = enumerate_darwin_interfaces();
        assert!(!entries.is_empty());
        assert_eq!(
            select_tunnel_interface_index(&entries, IpAddr::V4(Ipv4Addr::LOCALHOST)),
            None
        );
    }

    #[cfg(target_vendor = "apple")]
    #[test]
    fn darwin_truncated_netmask_sockaddr_parses_safely() {
        // BSD/Darwin getifaddrs may return truncated 7-byte sockaddr masks for 255.255.255.0
        // with sa_family == AF_UNSPEC (0) or AF_INET.
        let raw_unspec: [u8; 7] = [7, libc::AF_UNSPEC as u8, 0, 0, 255, 255, 255];
        let parsed_unspec = unsafe {
            netmask_to_ip(
                raw_unspec.as_ptr().cast::<libc::sockaddr>(),
                Some(IpAddr::V4(Ipv4Addr::new(10, 7, 0, 0))),
            )
        };
        assert_eq!(
            parsed_unspec,
            Some(IpAddr::V4(Ipv4Addr::new(255, 255, 255, 0)))
        );

        let raw_inet: [u8; 7] = [7, libc::AF_INET as u8, 0, 0, 255, 255, 255];
        let parsed_inet = unsafe {
            netmask_to_ip(
                raw_inet.as_ptr().cast::<libc::sockaddr>(),
                Some(IpAddr::V4(Ipv4Addr::new(10, 7, 0, 0))),
            )
        };
        assert_eq!(
            parsed_inet,
            Some(IpAddr::V4(Ipv4Addr::new(255, 255, 255, 0)))
        );
    }

    #[test]
    fn probe_peer_tcp_detects_reachable_and_unreachable_endpoints() {
        let listener = StdTcpListener::bind("127.0.0.1:0").expect("bind loopback listener");
        let port = listener.local_addr().unwrap().port();
        let host = CString::new("127.0.0.1").unwrap();

        let reachable = unsafe { rc_probe_peer_tcp(host.as_ptr(), port, 1_000) };
        assert_eq!(reachable, 1);

        drop(listener);
        let unreachable = unsafe { rc_probe_peer_tcp(host.as_ptr(), port, 500) };
        assert_eq!(unreachable, 0);
    }

    #[test]
    fn probe_peer_tcp_rejects_invalid_inputs() {
        let valid_host = CString::new("127.0.0.1").unwrap();
        let invalid_host = CString::new("not-an-ip").unwrap();
        let empty_host = CString::new("").unwrap();

        assert_eq!(unsafe { rc_probe_peer_tcp(ptr::null(), 80, 100) }, 0);
        assert_eq!(unsafe { rc_probe_peer_tcp(valid_host.as_ptr(), 0, 100) }, 0);
        assert_eq!(
            unsafe { rc_probe_peer_tcp(invalid_host.as_ptr(), 80, 100) },
            0
        );
        assert_eq!(
            unsafe { rc_probe_peer_tcp(empty_host.as_ptr(), 80, 100) },
            0
        );
    }
}

#[cfg(test)]
mod coordinate_session_tests {
    use super::*;

    struct RecordingSink {
        updates: Arc<Mutex<Vec<LocationCoordinates>>>,
        fail_after: Option<usize>,
    }

    impl LocationSink for RecordingSink {
        async fn set_location(&mut self, coordinates: LocationCoordinates) -> Result<(), ()> {
            let mut updates = self.updates.lock().unwrap();
            if let Some(limit) = self.fail_after
                && updates.len() >= limit
            {
                return Err(());
            }
            updates.push(coordinates);
            Ok(())
        }
    }

    #[test]
    fn coordinate_validation_checks_bounds_and_finiteness() {
        assert!(LocationCoordinates::validated(0.0, 0.0).is_ok());
        assert!(LocationCoordinates::validated(-90.0, -180.0).is_ok());
        assert!(LocationCoordinates::validated(90.0, 180.0).is_ok());
        assert!(LocationCoordinates::validated(90.0001, 0.0).is_err());
        assert!(LocationCoordinates::validated(-90.0001, 0.0).is_err());
        assert!(LocationCoordinates::validated(0.0, 180.0001).is_err());
        assert!(LocationCoordinates::validated(0.0, -180.0001).is_err());
        assert!(LocationCoordinates::validated(f64::NAN, 0.0).is_err());
        assert!(LocationCoordinates::validated(0.0, f64::INFINITY).is_err());
        assert!(LocationCoordinates::validated(f64::NEG_INFINITY, 0.0).is_err());
    }

    #[test]
    fn ffi_location_session_update_validates_and_handles_null() {
        assert_eq!(
            unsafe { rc_location_session_update(ptr::null_mut(), 37.0, -122.0) },
            2
        );

        let session = rc_location_session_create();
        assert!(!session.is_null());
        assert_eq!(unsafe { rc_location_session_update(session, 95.0, 0.0) }, 1);
        assert_eq!(
            unsafe { rc_location_session_update(session, f64::NAN, 0.0) },
            1
        );
        assert_eq!(
            unsafe { rc_location_session_update(session, 37.3346, -122.0090) },
            0
        );
        unsafe { rc_location_session_destroy(session) };
    }

    #[tokio::test]
    async fn notify_wakes_coordinate_loop_immediately_without_waiting_for_poll() {
        let initial = LocationCoordinates {
            latitude: 37.3346,
            longitude: -122.0090,
        };
        let next = LocationCoordinates {
            latitude: 37.3350,
            longitude: -122.0085,
        };

        let session = rc_location_session_create();
        {
            let session_ref = unsafe { &*session };
            *session_ref.coordinates.lock().unwrap() = initial;
        }
        let coordinates = Arc::clone(unsafe { &(*session).coordinates });
        let notify = Arc::clone(unsafe { &(*session).coordinate_notify });
        let cancellation = Arc::clone(unsafe { &(*session).cancelled });

        let recorded = Arc::new(Mutex::new(Vec::new()));
        let mut sink = RecordingSink {
            updates: Arc::clone(&recorded),
            fail_after: None,
        };

        let loop_task = tokio::spawn(async move {
            drive_location_updates(
                initial,
                &coordinates,
                &notify,
                &cancellation,
                Duration::from_secs(5),
                Duration::from_secs(10),
                &mut sink,
            )
            .await
        });

        sleep(Duration::from_millis(15)).await;
        let started = Instant::now();
        assert_eq!(
            unsafe { rc_location_session_update(session, next.latitude, next.longitude) },
            0
        );

        // Wait briefly for the immediate Notify-driven write.
        let mut delivered = false;
        for _ in 0..50 {
            if recorded.lock().unwrap().as_slice() == [next] {
                delivered = true;
                break;
            }
            sleep(Duration::from_millis(5)).await;
        }
        assert!(delivered, "coordinate update was not applied promptly");
        assert!(
            started.elapsed() < Duration::from_millis(250),
            "Notify wakeup took {:?}, expected immediate wakeup well under 5s poll interval",
            started.elapsed()
        );

        let cancel_started = Instant::now();
        unsafe { rc_location_session_cancel(session) };
        let result = timeout(Duration::from_millis(250), loop_task)
            .await
            .expect("cancellation should wake loop promptly via Notify")
            .expect("loop task panicked");
        assert_eq!(result, Ok(()));
        assert!(cancel_started.elapsed() < Duration::from_millis(250));

        unsafe { rc_location_session_destroy(session) };
    }

    #[tokio::test]
    async fn keep_alive_refresh_reapplies_unchanged_coordinates_on_interval() {
        let initial = LocationCoordinates {
            latitude: 51.5074,
            longitude: -0.1278,
        };
        let coordinates = Arc::new(Mutex::new(initial));
        let notify = Arc::new(Notify::new());
        let cancellation = Arc::new(AtomicBool::new(false));
        let recorded = Arc::new(Mutex::new(Vec::new()));
        let mut sink = RecordingSink {
            updates: Arc::clone(&recorded),
            fail_after: None,
        };

        let coords_clone = Arc::clone(&coordinates);
        let notify_clone = Arc::clone(&notify);
        let cancel_clone = Arc::clone(&cancellation);
        let loop_task = tokio::spawn(async move {
            drive_location_updates(
                initial,
                &coords_clone,
                &notify_clone,
                &cancel_clone,
                Duration::from_millis(10),
                Duration::from_millis(35),
                &mut sink,
            )
            .await
        });

        sleep(Duration::from_millis(95)).await;
        cancellation.store(true, Ordering::Release);
        notify.notify_one();

        let result = timeout(Duration::from_millis(250), loop_task)
            .await
            .expect("loop should terminate after cancellation")
            .expect("loop task panicked");
        assert_eq!(result, Ok(()));

        let applied = recorded.lock().unwrap();
        assert!(
            applied.len() >= 2,
            "expected at least 2 keep-alive refreshes, got {}",
            applied.len()
        );
        assert!(applied.iter().all(|c| *c == initial));
    }

    #[tokio::test]
    async fn apply_failure_stops_coordinate_loop_with_error() {
        let initial = LocationCoordinates {
            latitude: 35.6762,
            longitude: 139.6503,
        };
        let next = LocationCoordinates {
            latitude: 35.6800,
            longitude: 139.6510,
        };
        let coordinates = Arc::new(Mutex::new(next));
        let notify = Arc::new(Notify::new());
        let cancellation = Arc::new(AtomicBool::new(false));
        let mut sink = RecordingSink {
            updates: Arc::new(Mutex::new(Vec::new())),
            fail_after: Some(0),
        };

        let result = drive_location_updates(
            initial,
            &coordinates,
            &notify,
            &cancellation,
            Duration::from_millis(50),
            Duration::from_secs(4),
            &mut sink,
        )
        .await;
        assert_eq!(result, Err(LocationUpdateError::ApplyFailed));
    }

    #[tokio::test]
    async fn rapid_five_hz_coordinate_updates_are_delivered_in_order() {
        let initial = LocationCoordinates {
            latitude: 37.3300,
            longitude: -122.0100,
        };
        let steps = [
            LocationCoordinates {
                latitude: 37.3302,
                longitude: -122.0098,
            },
            LocationCoordinates {
                latitude: 37.3304,
                longitude: -122.0096,
            },
            LocationCoordinates {
                latitude: 37.3306,
                longitude: -122.0094,
            },
        ];

        let session = rc_location_session_create();
        {
            let session_ref = unsafe { &*session };
            *session_ref.coordinates.lock().unwrap() = initial;
        }
        let coordinates = Arc::clone(unsafe { &(*session).coordinates });
        let notify = Arc::clone(unsafe { &(*session).coordinate_notify });
        let cancellation = Arc::clone(unsafe { &(*session).cancelled });
        let recorded = Arc::new(Mutex::new(Vec::new()));
        let mut sink = RecordingSink {
            updates: Arc::clone(&recorded),
            fail_after: None,
        };

        let loop_task = tokio::spawn(async move {
            drive_location_updates(
                initial,
                &coordinates,
                &notify,
                &cancellation,
                Duration::from_secs(2),
                Duration::from_secs(10),
                &mut sink,
            )
            .await
        });

        sleep(Duration::from_millis(10)).await;
        let started = Instant::now();
        for step in steps {
            assert_eq!(
                unsafe { rc_location_session_update(session, step.latitude, step.longitude) },
                0
            );
            sleep(Duration::from_millis(20)).await;
        }

        for _ in 0..40 {
            if recorded.lock().unwrap().len() >= steps.len() {
                break;
            }
            sleep(Duration::from_millis(5)).await;
        }

        unsafe { rc_location_session_cancel(session) };
        let result = timeout(Duration::from_millis(250), loop_task)
            .await
            .expect("loop should exit promptly after cancel")
            .expect("loop task panicked");
        assert_eq!(result, Ok(()));
        assert_eq!(recorded.lock().unwrap().as_slice(), &steps);
        assert!(
            started.elapsed() < Duration::from_millis(400),
            "5 Hz update sequence took {:?}",
            started.elapsed()
        );

        unsafe { rc_location_session_destroy(session) };
    }

    #[tokio::test]
    async fn dual_stack_pairing_listener_accepts_both_ipv4_and_ipv6() {
        let listener = bind_dual_stack_pairing_listener().expect("dual-stack listener must bind");
        let port = listener.local_addr().unwrap().port();
        assert!(port > 0);

        let v4_client = tokio::spawn(async move {
            TcpStream::connect(SocketAddr::new(Ipv4Addr::LOCALHOST.into(), port))
                .await
                .expect("IPv4 loopback must connect to dual-stack pairing listener")
        });
        let (_accepted_v4, _) = timeout(Duration::from_secs(2), listener.accept())
            .await
            .expect("IPv4 accept timed out")
            .expect("IPv4 accept failed");
        let _ = v4_client.await.unwrap();

        let v6_client = tokio::spawn(async move {
            TcpStream::connect(SocketAddr::new(Ipv6Addr::LOCALHOST.into(), port))
                .await
                .expect("IPv6 loopback must connect to dual-stack pairing listener")
        });
        let (_accepted_v6, _) = timeout(Duration::from_secs(2), listener.accept())
            .await
            .expect("IPv6 accept timed out")
            .expect("IPv6 accept failed");
        let _ = v6_client.await.unwrap();
    }

    #[test]
    fn fallback_ipv4_utun_prioritizes_surge_and_singbox_vifs() {
        let entries = vec![
            InterfaceAddressEntry {
                name: "utun0".to_string(),
                index: 5,
                is_up: true,
                is_point_to_point: true,
                addr: Some("fe80::1".parse().unwrap()),
                netmask: None,
                dst_addr: None,
            },
            InterfaceAddressEntry {
                name: "utun2".to_string(),
                index: 9,
                is_up: true,
                is_point_to_point: true,
                addr: Some("172.18.0.1".parse().unwrap()),
                netmask: Some("255.255.255.252".parse().unwrap()),
                dst_addr: Some("172.18.0.1".parse().unwrap()),
            },
            InterfaceAddressEntry {
                name: "utun3".to_string(),
                index: 12,
                is_up: true,
                is_point_to_point: true,
                addr: Some("198.18.0.1".parse().unwrap()),
                netmask: Some("255.254.0.0".parse().unwrap()),
                dst_addr: Some("198.18.0.1".parse().unwrap()),
            },
        ];

        let primary = select_tunnel_interface_index(&entries, "10.7.0.1".parse().unwrap());
        assert_eq!(primary, None);
        let fallbacks = select_fallback_ipv4_utun_indices(&entries, primary);
        assert_eq!(
            fallbacks,
            vec![NonZeroU32::new(12).unwrap(), NonZeroU32::new(9).unwrap()]
        );
    }
}
