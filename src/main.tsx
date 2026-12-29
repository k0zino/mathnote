import { createRoot } from 'react-dom/client'
import './styles.css'
import App from './App'

const container = document.getElementById('root')
if (!container) throw new Error('缺少 #root')

createRoot(container).render(<App />)
