const authBox = document.getElementById("auth-box");
const userBox = document.getElementById("user-box");
const userEmail = document.getElementById("user-email");
const autoSaveEl = document.getElementById("auto-save");
const errEl = document.getElementById("err");

function renderState(s) {
  if (s && s.cloudToken && s.cloudEmail) {
    authBox.style.display = "none";
    userBox.style.display = "block";
    userEmail.textContent = s.cloudEmail;
    autoSaveEl.checked = !!s.autoSave;
  } else {
    authBox.style.display = "block";
    userBox.style.display = "none";
  }
}

chrome.runtime.sendMessage({ type: "AUTH_STATUS" }, renderState);

function submitAuth(type) {
  const email = document.getElementById("email").value.trim();
  const password = document.getElementById("password").value;
  errEl.style.display = "none";
  if (!email || !password) {
    errEl.textContent = "Nhập đầy đủ email và mật khẩu";
    errEl.style.display = "block";
    return;
  }
  chrome.runtime.sendMessage({ type, email, password }, (res) => {
    if (res && res.ok) {
      chrome.runtime.sendMessage({ type: "AUTH_STATUS" }, renderState);
    } else {
      errEl.textContent = (res && res.error) || "Đăng nhập thất bại";
      errEl.style.display = "block";
    }
  });
}

document.getElementById("btn-login").addEventListener("click", () => submitAuth("AUTH_LOGIN"));
document.getElementById("btn-reg").addEventListener("click", () => submitAuth("AUTH_REGISTER"));
document.getElementById("btn-logout").addEventListener("click", () => {
  chrome.runtime.sendMessage({ type: "AUTH_LOGOUT" }, () => renderState({}));
});
autoSaveEl.addEventListener("change", () => {
  chrome.runtime.sendMessage({ type: "SET_AUTO_SAVE", autoSave: autoSaveEl.checked });
});
